package app.etios.central;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.os.Bundle;
import android.os.Handler;
import android.speech.tts.TextToSpeech;
import java.util.HashMap;
import java.util.Locale;
import android.view.View;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;

/**
 * O painel v3 do homelab em tela cheia. O visual (inclusive os ícones de OBD, internet e GPS) vem do servidor;
 * o app só entrega o estado por uma ponte JavaScript (window.EtiosApp). Sem internet, mostra uma página local de reserva.
 */
public class PainelActivity extends Activity {
    String versao() { try { return getPackageManager().getPackageInfo(getPackageName(), 0).versionName; } catch (Exception e) { return "?"; } }
    private WebView web;
    private String url;
    private boolean reserva = false;
    private final Handler h = new Handler();
    private TextToSpeech voz;
    private boolean vozPronta = false;
    private String vozEstado = "iniciando";

    /** De https://host/torque/TOKEN vira https://host/TOKEN/v3. */
    static String urlPainel(String receptor) {
        String u = receptor.trim();
        int q = u.indexOf('?');
        if (q >= 0) u = u.substring(0, q);
        if (u.endsWith("/")) u = u.substring(0, u.length() - 1);
        return u.replace("/torque/", "/") + "/v3";
    }

    /** Ponte para o JavaScript do painel. */
    public class Ponte {
        /** 0.22: quem dirige e se a coleta da direção está ligada (Ajustes > Geral). */
        @JavascriptInterface
        public void direcao(String id, String nome, boolean coleta) {
            ObdService.dirPerfil = id == null ? "" : id; ObdService.dirNome = nome == null ? "" : nome; ObdService.dirColeta = coleta;
            ObdService.prefs(PainelActivity.this).edit().putString("dir_perfil", ObdService.dirPerfil).putString("dir_nome", ObdService.dirNome)
                    .putBoolean("dir_coleta", coleta).apply();
        }

        @JavascriptInterface
        public String status() { return Indicadores.statusJson(PainelActivity.this, versao()); }

        @JavascriptInterface
        public void abrirStatus() {
            h.post(new Runnable() { public void run() {
                startActivity(new Intent(PainelActivity.this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT));
            } });
        }

        /** Avisos de curva do mapa, com a voz do próprio Android (pt-BR). */
        @JavascriptInterface
        public void fala(final String texto, final double volume) {
            h.post(new Runnable() { public void run() {
                if (!vozPronta || texto == null) return;
                HashMap<String, String> p = new HashMap<String, String>();
                p.put(TextToSpeech.Engine.KEY_PARAM_VOLUME, String.valueOf(Math.max(0, Math.min(1, volume))));
                p.put(TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID, "aviso");
                pegaFoco(true);
                aud("voz do Android: pedida, volume " + volume);
                voz.speak(texto, TextToSpeech.QUEUE_FLUSH, p);
            } });
        }

        /** Abaixa a música enquanto o painel toca uma fala (voz do homelab). true = pega o foco; false = devolve. */
        @JavascriptInterface
        public void foco(final boolean sim) { pegaFoco(sim); }

        /** 0.15: toca a voz do homelab pelo canal de navegação do Android (separado da música), com reforço de volume. */
        @JavascriptInterface
        public void tocaVoz(final String src, final double nivel) { h.post(new Runnable() { public void run() { tocaVozNativa(src, nivel); } }); }

        @JavascriptInterface
        public void paraVoz() { h.post(new Runnable() { public void run() { aud("painel pediu parar a voz"); fimVoz("parado"); } }); }

        /** 0.18: devolve o foco, para voz e microfone e recria a voz do Android, sem fechar o app. */
        @JavascriptInterface
        public void reiniciarAudio() { h.post(new Runnable() { public void run() { reiniciaAudio(); } }); }

        /** 0.18: eventos de áudio dos últimos 30 minutos (foco, fala, microfone, erros, volume da música). */
        @JavascriptInterface
        public String audioDiag() { return audioDiagJson(); }

        /** Microfone para o Copiloto: "ok" ou "sem-permissao". */
        @JavascriptInterface
        public String microfone() { return temMic() ? "ok" : "sem-permissao"; }

        @JavascriptInterface
        public void pedeMicrofone() {
            h.post(new Runnable() { public void run() {
                if (android.os.Build.VERSION.SDK_INT >= 23) requestPermissions(new String[]{android.Manifest.permission.RECORD_AUDIO}, 7);
            } });
        }

        /** Começa a gravar a pergunta (até 12 s). Pausa a música enquanto ouve. */
        @JavascriptInterface
        public String gravar() { return comecaGravar(); }

        /** Para de gravar e envia ao homelab; a resposta volta em window.copResp(textoJson). */
        @JavascriptInterface
        public void gravarParar(final String perfil, final String ctx) { paraEEnvia(perfil, ctx); }

        /** "ok", "iniciando", "sem-ptbr" (falta a voz em português) ou "sem-motor" (nenhum motor de voz). */
        @JavascriptInterface
        public String vozStatus() { return vozEstado; }

        /** GPS e OBD direto do aparelho, no formato de /ultima: o painel funciona sem internet. */
        @JavascriptInterface
        public String leitura() { ObdService o = ObdService.eu; return o == null ? "{\"total\":0}" : o.leituraJson(); }

        /** Funções que este app oferece ao painel (o painel esconde o que faltar). */
        @JavascriptInterface
        public String recursos() { return "{\"versao\":\"" + versao() + "\",\"mic\":true,\"foco\":true,\"vozNativa\":true,\"apps\":true,\"navegador\":true,\"audio\":true,\"dtc\":true,\"bt\":true,\"midia\":true,\"discador\":true,\"chamada\":true,\"diag\":true,\"capa\":true,\"tocar\":true}"; }

        /** Códigos de falha: {lido, luz, gravados[], pendentes[]} (lido=0 enquanto não houver leitura). */
        @JavascriptInterface
        public String dtc() { return ObdService.dtcJson; }

        @JavascriptInterface
        public void dtcLer() { ObdService.pedeDtc = true; }

        /** Apaga os códigos e a luz. O painel só chama depois da confirmação na tela. */
        @JavascriptInterface
        public void dtcApagar(String confirmo) { if ("apagar".equals(confirmo)) ObdService.pedeApagar = true; }

        @JavascriptInterface
        public String bluetooth() { return Midia.bluetooth(); }

        @JavascriptInterface
        public String midia() { return Midia.json(PainelActivity.this); }
        @JavascriptInterface
        public boolean abreNavegador(final String u) {
            /* 0.17: abre no navegador da central só páginas do mesmo homelab do painel (ex.: Atualizar o app) */
            try {
                android.net.Uri a = android.net.Uri.parse(u), b = android.net.Uri.parse(url);
                if (a.getHost() == null || !a.getHost().equals(b.getHost()) || !("http".equals(a.getScheme()) || "https".equals(a.getScheme()))) return false;
                Intent i = new Intent(Intent.ACTION_VIEW, a).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                Intent c = new Intent(i).setPackage("com.android.chrome");
                if (c.resolveActivity(getPackageManager()) != null) { startActivity(c); return true; }
                if (i.resolveActivity(getPackageManager()) != null) { startActivity(i); return true; }
            } catch (Exception e) { }
            return false;
        }
        @JavascriptInterface
        public String midiaApps() { return Midia.apps(PainelActivity.this); }
        @JavascriptInterface
        public boolean abreApp(final String pacote) { return Midia.abreApp(PainelActivity.this, pacote); }

        @JavascriptInterface
        public void midiaComando(String c) { if (c != null) { aud("painel mandou mídia: " + c); Midia.comando(PainelActivity.this, c); } }

        /** 0.27: toca uma música pelo nome no Spotify da central; o resultado volta em window.musicaResp(estado). */
        @JavascriptInterface
        public void tocarMusica(final String titulo, final String artista) {
            h.post(new Runnable() { public void run() {
                Musica.toca(PainelActivity.this, h, titulo, artista, new Musica.Fim() { public void pronto(String estado) {
                    try { web.evaluateJavascript("window.musicaResp&&musicaResp('" + estado + "')", null); } catch (Exception ignorado) { }
                } });
            } });
        }

        @JavascriptInterface
        public void midiaPermissao() { h.post(new Runnable() { public void run() { Midia.abrePermissao(PainelActivity.this); } }); }

        @JavascriptInterface
        public boolean discador(String numero) { return Midia.discador(PainelActivity.this, numero); }

        /** Ligação percebida pela notificação do app de telefone: {ativa, estado, nome, texto, desde, app, acoes[]}. */
        @JavascriptInterface
        public String chamada() { return Notificacoes.chamadaJson; }

        @JavascriptInterface
        public boolean chamadaAcao(int i) { return Notificacoes.acao(i); }

        @JavascriptInterface
        public boolean chamadaAbrir() { return Notificacoes.abrir(); }

        /** Últimas notificações (só pacote|categoria|contínua, sem texto) para diagnóstico em Ajustes → Sobre. */
        @JavascriptInterface
        public String notifDiag() { return Notificacoes.diagJson(); }

        /** 0.11: apps da central, sessões de mídia, som ativo e avisos recebidos (só nomes). */
        @JavascriptInterface
        public String midiaDiag() { return Diag.json(PainelActivity.this); }

        /** 0.11: música anunciada pela central por aviso (título/artista) e se há som tocando. */
        @JavascriptInterface
        public String musicaCentral() { return Diag.musica(PainelActivity.this); }

        /** 0.12: capa da música (data URL) ou vazio. */
        @JavascriptInterface
        public String ligacao() { return "{\"modo\":" + Diag.modoAudio + ",\"sco\":" + Diag.scoAudio + "}"; }
        @android.webkit.JavascriptInterface
        public String capa() { return Midia.capa(PainelActivity.this); }

        @JavascriptInterface
        public void tentarDeNovo() { h.post(new Runnable() { public void run() { carrega(); } }); }
    }

    // Página local mínima para quando o homelab não responde: os 3 ícones e o aviso de que a viagem está sendo guardada.
    static final String RESERVA = "<!DOCTYPE html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>"
            + "<style>body{margin:0;background:#0b0b0c;color:#f5f5f7;font-family:Roboto,Arial,sans-serif;height:100vh;overflow:hidden}"
            + ".t{position:absolute;left:12px;top:6px;padding:4px 12px;border-radius:15px;background:#161618;font-size:16px;color:#e5e5ea}"
            + ".i{position:absolute;right:12px;top:6px;display:-webkit-flex;display:flex;background:#161618;border-radius:15px;padding:6px 10px}"
            + ".i span{display:-webkit-flex;display:flex;-webkit-align-items:center;align-items:center;margin:0 6px;font-size:13px;color:#a1a1a6}"
            + ".b{display:inline-block;width:10px;height:10px;border-radius:5px;margin-right:6px;background:#8e8e93}"
            + ".c{position:absolute;left:50%;top:50%;width:560px;margin:-150px 0 0 -280px;background:#161618;border-radius:16px;padding:26px 28px;box-sizing:border-box;text-align:center}"
            + "h1{font-size:26px;margin:0 0 10px}p{font-size:17px;line-height:1.4;color:#a1a1a6;margin:0 0 24px}"
            + "a{display:inline-block;background:#0a84ff;color:#fff;text-decoration:none;font-size:19px;font-weight:600;padding:18px 36px;border-radius:12px}</style></head><body>"
            + "<div class='t' id='h'>--:--</div><div class='i'><span><i class='b' id='o'></i>OBD</span><span><i class='b' id='n'></i>Internet</span><span><i class='b' id='g'></i>GPS</span></div>"
            + "<div class='c'><h1>Sem conexão com o homelab</h1><p id='m'>O app continua lendo o carro e guardando a viagem.<br>Tudo é enviado quando a internet voltar.</p>"
            + "<a href='#' onclick='EtiosApp.tentarDeNovo();return false'>Tentar de novo</a></div>"
            + "<script>var C={ok:'#30d158',conectando:'#ff9f0a',fraco:'#ff9f0a',off:'#ff453a'};"
            + "function a(){var d=new Date();document.getElementById('h').textContent=('0'+d.getHours()).slice(-2)+':'+('0'+d.getMinutes()).slice(-2);"
            + "try{var s=JSON.parse(EtiosApp.status());document.getElementById('o').style.background=C[s.obd];"
            + "document.getElementById('n').style.background=C[s.net];document.getElementById('g').style.background=C[s.gps];"
            + "if(s.fila>1)document.getElementById('m').innerHTML='O app continua lendo o carro.<br>'+s.fila+' leituras guardadas, enviadas quando a internet voltar.';}catch(e){}}"
            + "a();setInterval(a,1000);</script></body></html>";

    void carrega() {
        reserva = false;
        web.getSettings().setCacheMode(Indicadores.temRede(this) ? WebSettings.LOAD_DEFAULT : WebSettings.LOAD_CACHE_ELSE_NETWORK);
        web.loadUrl(url);
    }

    File copia() { return new File(getFilesDir(), "painel3.html"); }

    /** Com internet, guarda uma cópia do painel no aparelho, para abrir mesmo sem rede. */
    void guardaCopia() {
        new Thread(new Runnable() { public void run() {
            HttpURLConnection c = null;
            try {
                c = (HttpURLConnection) new URL(url).openConnection();
                c.setConnectTimeout(10000); c.setReadTimeout(20000);
                if (c.getResponseCode() != 200) return;
                InputStream in = c.getInputStream();
                ByteArrayOutputStream b = new ByteArrayOutputStream();
                byte[] buf = new byte[16384]; int n;
                while ((n = in.read(buf)) > 0) b.write(buf, 0, n);
                String html = b.toString("UTF-8");
                if (!html.contains("</html>") || html.length() < 20000) return;
                File tmp = new File(getFilesDir(), "painel3.tmp");
                FileOutputStream f = new FileOutputStream(tmp);
                f.write(b.toByteArray()); f.close();
                tmp.renameTo(copia());
            } catch (Exception e) { /* sem rede: fica a cópia anterior */ }
            finally { if (c != null) c.disconnect(); }
        } }, "copia-painel").start();
    }

    /** Abre a cópia local com o mesmo endereço do painel (mesmo localStorage e mesmos caminhos). */
    boolean abreCopia(WebView v) {
        try {
            File f = copia();
            if (!f.exists()) return false;
            byte[] b = new byte[(int) f.length()];
            FileInputStream in = new FileInputStream(f);
            int lido = 0; while (lido < b.length) { int n = in.read(b, lido, b.length - lido); if (n < 0) break; lido += n; }
            in.close();
            v.loadDataWithBaseURL(url, new String(b, 0, lido, "UTF-8"), "text/html", "UTF-8", url);
            return true;
        } catch (Exception e) { return false; }
    }

    private final Runnable vigia = new Runnable() {
        public void run() {
            // Na página de reserva, volta ao painel assim que o homelab aceitar um envio (sinal de internet de verdade).
            if (reserva && System.currentTimeMillis() - ObdService.ultimoEnvioOk < 5000) { carrega(); guardaCopia(); }
            // Mapas: sem rede, usa o que já está guardado mesmo se vencido.
            web.getSettings().setCacheMode(Indicadores.temRede(PainelActivity.this) ? WebSettings.LOAD_DEFAULT : WebSettings.LOAD_CACHE_ELSE_NETWORK);
            h.postDelayed(this, 3000);
        }
    };

    @Override
    @SuppressWarnings("deprecation")
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        try { Diag.inicia(this); } catch (Exception ignorado) { }
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_FULLSCREEN);
        web = new WebView(this);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setCacheMode(WebSettings.LOAD_DEFAULT);
        s.setTextZoom(100); // ignora a fonte grande do sistema: o painel foi desenhado para 1024x600
        web.setBackgroundColor(Color.BLACK);
        web.addJavascriptInterface(new Ponte(), "EtiosApp");
        voz = new TextToSpeech(this, new TextToSpeech.OnInitListener() {
            public void onInit(int st) {
                if (st == TextToSpeech.SUCCESS) {
                    int r = voz.setLanguage(new Locale("pt", "BR"));
                    vozPronta = r != TextToSpeech.LANG_MISSING_DATA && r != TextToSpeech.LANG_NOT_SUPPORTED;
                    vozEstado = vozPronta ? "ok" : "sem-ptbr";
                    try {
                        voz.setAudioAttributes(new android.media.AudioAttributes.Builder()
                                .setUsage(android.media.AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
                                .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH).build());
                        voz.setOnUtteranceProgressListener(new android.speech.tts.UtteranceProgressListener() {
                            public void onStart(String id) { aud("voz do Android: começou " + comoEsta()); }
                            public void onDone(String id) { aud("voz do Android: falou"); pegaFoco(false); }
                            @SuppressWarnings("deprecation") public void onError(String id) { aud("voz do Android: erro"); pegaFoco(false); }
                            public void onStop(String id, boolean interrompida) { pegaFoco(false); }
                        });
                    } catch (Exception ignorado) { }
                } else vozEstado = "sem-motor";
            }
        });
        web.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView v, String u) { if (!reserva) executaPendente(1800); }
            @Override
            public void onReceivedError(WebView v, int code, String desc, String falhou) {
                if (falhou != null && falhou.equals(url)) {
                    if (abreCopia(v)) return; // sem rede: painel guardado, com GPS e OBD locais
                    reserva = true;
                    v.loadDataWithBaseURL(null, RESERVA, "text/html", "UTF-8", null);
                }
            }
        });
        setContentView(web);
        url = urlPainel(ObdService.prefs(this).getString("url", ""));
        pegaPendente(getIntent());
        carrega();
        guardaCopia();
    }

    @Override
    protected void onResume() {
        super.onResume();
        aud("app na frente " + comoEsta());
        h.removeCallbacks(observaSom); h.post(observaSom);
        getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
        h.post(vigia);
        Bolha.esconde(this);
    }

    @Override
    protected void onPause() { super.onPause(); aud("app saiu da frente " + comoEsta()); h.removeCallbacks(vigia); Bolha.mostra(this); }

    // ---------- 0.26: pedidos vindos de fora (assistente e links de endereço) ----------
    private String pendente = null;

    @Override
    protected void onNewIntent(Intent i) {
        super.onNewIntent(i);
        setIntent(i);
        pegaPendente(i);
        executaPendente(300);
    }

    static String js(String s) { return org.json.JSONObject.quote(s == null ? "" : s); }

    void pegaPendente(Intent i) {
        if (i == null) return;
        String a = i.getStringExtra("bino_acao");
        if (a == null) return;
        i.removeExtra("bino_acao");
        if ("ouvir".equals(a)) {
            pendente = "if(window.abreCop){abreCop();setTimeout(function(){if(window.micCop&&!window.COP_OUVE)micCop();},700);}";
        } else if ("destino".equals(a)) {
            String nome = i.getStringExtra("nome"), lat = i.getStringExtra("lat"), lon = i.getStringExtra("lon");
            if (lat != null && lon != null) {
                double la, lo;
                try { la = Double.parseDouble(lat); lo = Double.parseDouble(lon); } catch (Exception e) { return; }
                pendente = "if(window.escolhe){tab='mapa';render();setTimeout(function(){escolhe({nome:" + js(nome) + ",lat:" + la + ",lon:" + lo + "});},300);}";
            } else if (nome != null) {
                pendente = "if(window.irPara)irPara(" + js(nome) + ");";
            }
        }
    }

    void executaPendente(long atraso) {
        if (pendente == null) return;
        h.postDelayed(new Runnable() { public void run() {
            if (pendente == null || reserva) return;
            final String p = pendente;
            pendente = null;
            try { web.evaluateJavascript(p, null); } catch (Exception ignorado) { }
        } }, atraso);
    }

    // ---------- 0.14: foco de áudio (música abaixa na fala) e microfone do Copiloto ----------
    private android.media.MediaRecorder grav;
    private File gravArq;
    private android.media.AudioManager am() { return (android.media.AudioManager) getSystemService(AUDIO_SERVICE); }
    private final android.media.AudioManager.OnAudioFocusChangeListener focoL = new android.media.AudioManager.OnAudioFocusChangeListener() { public void onAudioFocusChange(int f) { aud("foco mudou para " + f + " " + comoEsta()); } };

    @SuppressWarnings("deprecation")
    void pegaFoco(boolean sim) {
        try {
            if (sim) {
                h.removeCallbacks(confereSom);
                if (!focoTem) volMus.guarda(am().getStreamVolume(android.media.AudioManager.STREAM_MUSIC));
                int r = am().requestAudioFocus(focoL, android.media.AudioManager.STREAM_MUSIC, android.media.AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK);
                focoTem = true; focoDesde = System.currentTimeMillis();
                aud("pedi foco (abaixar música) r=" + r + " vol=" + volMus.antes() + " " + comoEsta());
                h.removeCallbacks(vigiaFoco); h.postDelayed(vigiaFoco, 4000);
            } else {
                // microfone ainda aberto: a central segura a música no zero; quem fecha o microfone devolve
                if (grav != null) return;
                int saiu = am().abandonAudioFocus(focoL);
                aud("soltei o foco r=" + saiu + " tinha=" + focoTem + " " + comoEsta());
                if (focoTem) {
                    focoTem = false;
                    int v = am().getStreamVolume(android.media.AudioManager.STREAM_MUSIC), alvo = volMus.aoDevolver(v);
                    if (alvo >= 0) {
                        am().setStreamVolume(android.media.AudioManager.STREAM_MUSIC, alvo, 0);
                        aud("devolvi foco; a música tinha caído de " + alvo + " para " + v + ": restaurei");
                    } else aud("devolvi foco vol=" + v);
                    conferidas = 0;
                    h.removeCallbacks(confereSom); h.postDelayed(confereSom, 1500);
                }
            }
        } catch (Exception e) { aud("foco: erro " + e.getClass().getSimpleName()); }
    }

    /** 0.29: só para o registro. Qual player está com a música e o volume máximo da central, para achar quem deixa o som baixo. */
    private String quemToca() {
        String player = "?";
        try {
            android.media.session.MediaController mc = Midia.sessao(this);
            android.media.session.PlaybackState ps = mc == null ? null : mc.getPlaybackState();
            player = mc == null ? "nenhum" : mc.getPackageName() + " estado=" + (ps == null ? -1 : ps.getState());
        } catch (Exception semPermissao) { }
        return "max=" + am().getStreamMaxVolume(android.media.AudioManager.STREAM_MUSIC) + " player=" + player;
    }
    /** 0.29: retrato do áudio para o registro. Sem texto de fala nem título de música. */
    private String comoEsta() {
        try {
            android.media.AudioManager a = am();
            return "[vol=" + a.getStreamVolume(android.media.AudioManager.STREAM_MUSIC) + (a.isMusicActive() ? " tocando" : " parada")
                    + " modo=" + a.getMode() + " bt=" + (a.isBluetoothA2dpOn() ? 1 : 0) + " fio=" + (a.isWiredHeadsetOn() ? 1 : 0)
                    + " falante=" + (a.isSpeakerphoneOn() ? 1 : 0) + " " + quemToca() + "]";
        } catch (Exception e) { return "[sem estado: " + e.getClass().getSimpleName() + "]"; }
    }
    /** 0.29: a cada 2 s anota o que mudou (volume, música ativa, player), inclusive um pausar e tocar feito à mão. */
    private String vigiado = "";
    private final Runnable observaSom = new Runnable() { public void run() {
        String agora = comoEsta();
        if (!agora.equals(vigiado)) { aud("som mudou " + agora); vigiado = agora; }
        h.postDelayed(this, 2000);
    } };
    private volatile boolean focoTem = false;
    private volatile long focoDesde = 0, gravDesde = 0;
    private final VolumeMusica volMus = new VolumeMusica();
    private int conferidas = 0;
    /** 0.28: 1,5 s e 5 s depois da fala, faz sozinho o que o "Reiniciar áudio" faz com a música: solta o foco de novo e confere o volume. */
    private final Runnable confereSom = new Runnable() { public void run() {
        if (focoTem || grav != null || vozMp != null || (voz != null && voz.isSpeaking())) return;
        try {
            boolean soAnota = conferidas >= 2;   // a terceira passada, aos 15 s, só registra
            if (!soAnota) am().abandonAudioFocus(focoL);
            int v = am().getStreamVolume(android.media.AudioManager.STREAM_MUSIC), alvo = soAnota ? -1 : volMus.aoConferir(v);
            if (alvo >= 0) am().setStreamVolume(android.media.AudioManager.STREAM_MUSIC, alvo, 0);
            aud("conferi o som: vol=" + v + (am().isMusicActive() ? " tocando" : " parada") + " " + comoEsta() + (alvo >= 0 ? ", voltei para " + alvo : ""));
            if (++conferidas < 3) h.postDelayed(this, conferidas == 1 ? 3500 : 10000);
        } catch (Exception e) { aud("conferi o som: erro " + e.getClass().getSimpleName()); }
    } };
    private static final java.util.ArrayDeque<String> audLog = new java.util.ArrayDeque<String>();
    /** 0.19: o serviço do OBD também escreve no registro (o painel envia ao homelab). */
    static void audGlobal(String s) { aud(s); }
    static void aud(String s) {
        long t = System.currentTimeMillis();
        synchronized (audLog) {
            audLog.addLast(t + "|" + s);
            while (audLog.size() > 1200) audLog.removeFirst();
            while (!audLog.isEmpty() && t - Long.parseLong(audLog.peekFirst().split("\\|", 2)[0]) > 1800000) audLog.removeFirst();
        }
    }
    String audioDiagJson() {
        org.json.JSONArray a = new org.json.JSONArray();
        synchronized (audLog) { for (String s : audLog) { String[] x = s.split("\\|", 2); try { a.put(new org.json.JSONObject().put("t", Long.parseLong(x[0]) / 1000.0).put("e", x[1])); } catch (Exception ignorado) { } } }
        try {
            return new org.json.JSONObject().put("foco", focoTem).put("voz", vozMp != null).put("mic", grav != null)
                    .put("musica", am().getStreamVolume(android.media.AudioManager.STREAM_MUSIC)).put("musicaMax", am().getStreamMaxVolume(android.media.AudioManager.STREAM_MUSIC))
                    .put("tocando", am().isMusicActive()).put("eventos", a).toString();
        } catch (Exception e) { return "{\"eventos\":[]}"; }
    }
    /** Vigia: se o foco ficou preso sem nada tocando (ou passou de 25 s), devolve. A música não fica baixa. */
    private final Runnable vigiaFoco = new Runnable() { public void run() {
        if (!focoTem) return;
        long ag = System.currentTimeMillis();
        boolean ocupado = vozMp != null || grav != null || (voz != null && voz.isSpeaking());
        if (grav != null && ag - gravDesde > 15000) { aud("vigia: microfone aberto há mais de 15 s, fechei"); cancelaGravacao(); ocupado = vozMp != null; }
        if ((!ocupado && ag - focoDesde > 3000) || ag - focoDesde > 25000) {
            aud("vigia: foco preso há " + (ag - focoDesde) / 1000 + " s, devolvi");
            if (vozMp != null) paraVozNativa();
            pegaFoco(false);
        } else h.postDelayed(vigiaFoco, 3000);
    } };
    synchronized void cancelaGravacao() {
        if (grav == null) return;
        try { grav.stop(); } catch (Exception ignorado) { }
        try { grav.release(); } catch (Exception ignorado) { }
        grav = null;
    }
    void reiniciaAudio() {
        aud("reiniciar áudio pedido " + comoEsta());
        cancelaGravacao();
        paraVozNativa();
        try { if (voz != null) voz.stop(); } catch (Exception ignorado) { }
        focoTem = true; pegaFoco(false);
        try {
            int alvo = volMus.aoReiniciar(am().getStreamVolume(android.media.AudioManager.STREAM_MUSIC));
            if (alvo >= 0) { am().setStreamVolume(android.media.AudioManager.STREAM_MUSIC, alvo, 0); aud("reiniciar: a música estava no zero, voltei para " + alvo); }
        } catch (Exception ignorado) { }
        try { web.evaluateJavascript("window.vozFim&&vozFim('parado')", null); } catch (Exception ignorado) { }
    }

    private android.media.MediaPlayer vozMp;
    private android.media.audiofx.LoudnessEnhancer vozReforco;

    void paraVozNativa() {
        try { if (vozReforco != null) vozReforco.release(); } catch (Exception ignorado) { }
        vozReforco = null;
        try { if (vozMp != null) { vozMp.stop(); vozMp.release(); } } catch (Exception ignorado) { }
        vozMp = null;
    }

    void fimVoz(String como) {
        paraVozNativa();
        pegaFoco(false);
        try { web.evaluateJavascript("window.vozFim&&vozFim('" + como + "')", null); } catch (Exception ignorado) { }
    }

    void tocaVozNativa(String src, double nivel) {
        paraVozNativa();
        if (src == null || src.length() == 0) return;
        try {
            String fonte = src;
            if (src.startsWith("data:")) {
                int v = src.indexOf(',');
                byte[] b = android.util.Base64.decode(src.substring(v + 1), android.util.Base64.DEFAULT);
                File f = new File(getCacheDir(), "voz.mp3");
                java.io.FileOutputStream o = new java.io.FileOutputStream(f);
                o.write(b); o.close();
                fonte = f.getAbsolutePath();
            }
            final android.media.MediaPlayer mp = new android.media.MediaPlayer();
            mp.setAudioAttributes(new android.media.AudioAttributes.Builder()
                    .setUsage(android.media.AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
                    .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH).build());
            mp.setDataSource(fonte);
            final int ganho = nivel >= 3 ? 1500 : nivel >= 2 ? 900 : 400; // mB de reforço
            final long pedida = System.currentTimeMillis();
            aud("voz do homelab: preparando, canal nav, reforço " + ganho + " mB " + comoEsta());
            mp.setOnPreparedListener(new android.media.MediaPlayer.OnPreparedListener() { public void onPrepared(android.media.MediaPlayer m) {
                try { if (android.os.Build.VERSION.SDK_INT >= 19) { vozReforco = new android.media.audiofx.LoudnessEnhancer(m.getAudioSessionId()); vozReforco.setTargetGain(ganho); vozReforco.setEnabled(true); } } catch (Exception ignorado) { }
                pegaFoco(true);
                aud("voz do homelab: tocando, pronta em " + (System.currentTimeMillis() - pedida) + " ms, dura " + m.getDuration() + " ms");
                m.start();
                h.postDelayed(new Runnable() { public void run() { if (vozMp == m) try { aud("voz do homelab: aos 500 ms tocando=" + m.isPlaying() + " posição=" + m.getCurrentPosition() + " " + comoEsta()); } catch (Exception ignorado) { } } }, 500);
            } });
            mp.setOnCompletionListener(new android.media.MediaPlayer.OnCompletionListener() { public void onCompletion(android.media.MediaPlayer m) { aud("voz do homelab: fim, " + m.getCurrentPosition() + " de " + m.getDuration() + " ms, " + (System.currentTimeMillis() - pedida) + " ms desde o pedido"); fimVoz("ok"); } });
            mp.setOnErrorListener(new android.media.MediaPlayer.OnErrorListener() { public boolean onError(android.media.MediaPlayer m, int a, int b) { aud("voz do homelab: erro " + a + "/" + b); fimVoz("erro"); return true; } });
            vozMp = mp;
            mp.prepareAsync();
        } catch (Exception e) { aud("voz do homelab: falhou " + e.getClass().getSimpleName()); fimVoz("erro"); }
    }

    boolean temMic() {
        return android.os.Build.VERSION.SDK_INT < 23 || checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) == android.content.pm.PackageManager.PERMISSION_GRANTED;
    }

    @SuppressWarnings("deprecation")
    synchronized String comecaGravar() {
        if (!temMic()) return "sem-permissao";
        if (grav != null && System.currentTimeMillis() - gravDesde > 15000) { aud("microfone preso: reabri"); cancelaGravacao(); }
        if (grav != null) return "ja";
        try {
            gravArq = new File(getCacheDir(), "fala.m4a");
            android.media.MediaRecorder r = new android.media.MediaRecorder();
            r.setAudioSource(android.media.MediaRecorder.AudioSource.MIC);
            r.setOutputFormat(android.media.MediaRecorder.OutputFormat.MPEG_4);
            r.setAudioEncoder(android.media.MediaRecorder.AudioEncoder.AAC);
            r.setAudioSamplingRate(16000);
            r.setAudioChannels(1);
            r.setAudioEncodingBitRate(32000);
            r.setMaxDuration(12000);
            r.setOutputFile(gravArq.getAbsolutePath());
            r.prepare();
            h.removeCallbacks(confereSom);
            // o volume é lido antes: com o microfone ligado a central zera a música
            if (!focoTem) volMus.guarda(am().getStreamVolume(android.media.AudioManager.STREAM_MUSIC));
            focoTem = true;
            try { am().requestAudioFocus(focoL, android.media.AudioManager.STREAM_MUSIC, android.media.AudioManager.AUDIOFOCUS_GAIN_TRANSIENT); } catch (Exception ignorado) { }
            r.start();
            grav = r; gravDesde = System.currentTimeMillis(); focoDesde = gravDesde;
            aud("microfone aberto (música pausada) vol=" + volMus.antes());
            h.removeCallbacks(vigiaFoco); h.postDelayed(vigiaFoco, 4000);
            return "ok";
        } catch (Exception e) {
            grav = null;
            pegaFoco(false);
            return "erro:" + e.getClass().getSimpleName();
        }
    }

    void resposta(final String json) {
        h.post(new Runnable() { public void run() {
            try { web.evaluateJavascript("window.copResp&&copResp(" + org.json.JSONObject.quote(json) + ")", null); } catch (Exception ignorado) { }
        } });
    }

    void paraEEnvia(final String perfil, final String ctx) {
        final File f;
        synchronized (this) {
            if (grav == null) { resposta("{\"ok\":false,\"erro\":\"não estava gravando\"}"); return; }
            boolean ok = true;
            try { grav.stop(); } catch (Exception e) { ok = false; }
            try { grav.release(); } catch (Exception ignorado) { }
            grav = null;
            aud("microfone fechado, enviando");
            pegaFoco(false);
            if (!ok) { resposta("{\"ok\":false,\"erro\":\"gravação muito curta\"}"); return; }
            f = gravArq;
        }
        new Thread(new Runnable() { public void run() {
            HttpURLConnection c = null;
            try {
                byte[] b = new byte[(int) f.length()];
                FileInputStream in = new FileInputStream(f);
                int lido = 0; while (lido < b.length) { int n = in.read(b, lido, b.length - lido); if (n < 0) break; lido += n; }
                in.close();
                String alvo = url + "/copiloto/pergunta?perfil=" + java.net.URLEncoder.encode(perfil == null ? "p1" : perfil, "UTF-8")
                        + "&ctx=" + java.net.URLEncoder.encode(ctx == null ? "{}" : ctx, "UTF-8");
                c = (HttpURLConnection) new URL(alvo).openConnection();
                c.setConnectTimeout(10000); c.setReadTimeout(120000);
                c.setDoOutput(true); c.setRequestMethod("POST");
                c.setRequestProperty("Content-Type", "audio/mp4");
                c.setFixedLengthStreamingMode(lido);
                c.getOutputStream().write(b, 0, lido);
                InputStream r = c.getResponseCode() == 200 ? c.getInputStream() : c.getErrorStream();
                ByteArrayOutputStream o = new ByteArrayOutputStream();
                byte[] buf = new byte[16384]; int n;
                while (r != null && (n = r.read(buf)) > 0) o.write(buf, 0, n);
                resposta(o.toString("UTF-8"));
            } catch (Exception e) {
                resposta("{\"ok\":false,\"erro\":\"sem conexão com o homelab\"}");
            } finally { if (c != null) c.disconnect(); }
        } }, "copiloto-envio").start();
    }

    @Override
    protected void onDestroy() {
        h.removeCallbacks(observaSom);
        if (voz != null) voz.shutdown();
        super.onDestroy();
    }
}
