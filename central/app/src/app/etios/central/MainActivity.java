package app.etios.central;

import android.app.Activity;
import android.app.AlertDialog;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;

import java.net.HttpURLConnection;
import java.net.URL;
import java.util.ArrayList;
import java.util.List;

/**
 * 0.23: tela de conexão redesenhada (visual da proposta "Séria"): tudo centralizado num cartão.
 * Sem servidor: um campo só e o botão Conectar, que testa o endereço antes de salvar.
 * Com servidor: estado da leitura, Abrir painel e os ajustes do aparelho.
 * A interface continua montada em código (sem XML).
 */
public class MainActivity extends Activity {
    static final int FUNDO = Color.rgb(11, 11, 12), CARTAO = Color.rgb(28, 28, 30), CAMPO = Color.rgb(44, 44, 46),
            TINTA = Color.rgb(245, 245, 247), MUDO = Color.rgb(161, 161, 166), AZUL = Color.rgb(10, 111, 224),
            VERDE = Color.rgb(48, 209, 88), LARANJA = Color.rgb(255, 159, 10), VERMELHO = Color.rgb(255, 105, 97);

    private TextView tStatus, tAdaptador, tMsg, tVoz;
    private Indicadores ind;
    private EditText eUrl;
    private Button bConectar;
    private FrameLayout raiz;
    private final Handler h = new Handler();
    private boolean jaAbriu = false, conectando = false, editando = false;

    private final Runnable atualiza = new Runnable() {
        public void run() {
            resumo();
            if (tStatus != null && ind != null && tAdaptador != null) {
                long seg = ObdService.ultimaLeitura == 0 ? -1 : (System.currentTimeMillis() - ObdService.ultimaLeitura) / 1000;
                ind.atualiza();
                tStatus.setText((ObdService.obdOk ? "● " : "○ ") + ObdService.status
                        + "\nÚltima leitura " + (seg < 0 ? "nenhuma ainda" : "há " + seg + " s")
                        + " · enviadas " + ObdService.enviadas + " · na fila " + ObdService.fila);
                tStatus.setTextColor(ObdService.obdOk ? VERDE : LARANJA);
                tAdaptador.setText("Adaptador: " + (ObdService.adaptador.length() > 0 ? ObdService.adaptador : prefs().getString("nome", "automático")));
            }
            h.postDelayed(this, 1000);
        }
    };

    SharedPreferences prefs() { return ObdService.prefs(this); }

    int dp(int v) { return (int) (v * getResources().getDisplayMetrics().density); }

    GradientDrawable fundo(int cor, int raio) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(cor);
        g.setCornerRadius(dp(raio));
        return g;
    }

    TextView texto(String s, int sp, int cor, boolean negrito) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(cor);
        t.setGravity(Gravity.CENTER_HORIZONTAL);
        t.setLineSpacing(0, 1.15f);
        if (negrito) t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        return t;
    }

    Button botao(String s, boolean principal, View.OnClickListener l) {
        Button b = new Button(this);
        b.setText(s);
        b.setTextSize(principal ? 19 : 16);
        b.setAllCaps(false);
        b.setTextColor(TINTA);
        b.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        b.setBackground(fundo(principal ? AZUL : CAMPO, principal ? 28 : 22));
        b.setStateListAnimator(null);
        b.setOnClickListener(l);
        return b;
    }

    LinearLayout.LayoutParams lp(int w, int hgt, int topo) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(w, hgt);
        p.topMargin = dp(topo);
        return p;
    }

    /** Ícone do Bino centralizado, com o título e a frase de apoio. */
    void cabecalho(LinearLayout c, String titulo, String sub) {
        ImageView ic = new ImageView(this);
        ic.setImageResource(getApplicationInfo().icon);
        c.addView(ic, lp(dp(72), dp(72), 0));
        c.addView(texto(titulo, 26, TINTA, true), lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 14));
        if (sub != null) c.addView(texto(sub, 16, MUDO, false), lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 6));
    }

    LinearLayout cartao() {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setGravity(Gravity.CENTER_HORIZONTAL);
        c.setBackground(fundo(CARTAO, 24));
        c.setPadding(dp(32), dp(28), dp(32), dp(28));
        return c;
    }

    void mostra(View cartao) {
        raiz.removeAllViews();
        ScrollView sv = new ScrollView(this);
        sv.setFillViewport(true);
        FrameLayout meio = new FrameLayout(this);
        meio.setPadding(dp(24), dp(20), dp(24), dp(20));
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(Math.min(dp(560), getResources().getDisplayMetrics().widthPixels - dp(48)),
                FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.CENTER);
        meio.addView(cartao, p);
        sv.addView(meio, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        raiz.addView(sv);
    }

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        raiz = new FrameLayout(this);
        raiz.setBackgroundColor(FUNDO);
        setContentView(raiz);
        voz = new android.speech.tts.TextToSpeech(this, new android.speech.tts.TextToSpeech.OnInitListener() {
            public void onInit(int st) {
                vozCod = st == android.speech.tts.TextToSpeech.SUCCESS ? voz.setLanguage(new java.util.Locale("pt", "BR")) : -99;
                vozOk = vozCod >= 0;
                if (tVoz != null) tVoz.setText(vozMsg());
            }
        });
        desenha();
        startService(new Intent(this, ObdService.class));
        if (getIntent().getBooleanExtra("auto", false) && passoAtual() < 0) abreSeConfigurado();
    }

    void desenha() {
        tStatus = null; tResumo = null; bAcao = null;
        h.removeCallbacks(consulta);
        if (editando || prefs().getString("url", "").length() == 0) {
            if (Servidor.HOST.length() > 0 && !digitar) telaCodigo(); else telaConectar();
        } else if (passoAtual() >= 0) telaPasso(passoAtual());
        else telaStatus();
    }

    /* ---------- conectar por código: o endereço vem no app, o Dono aprova na configuração do Bino ---------- */
    private boolean digitar = false;
    private String segredo = null, codigo = null;
    private long expiraEm = 0;
    private TextView tCodigo, tCodMsg;
    private Button bCodigo;

    void telaCodigo() {
        LinearLayout c = cartao();
        cabecalho(c, "Conectar ao seu servidor", codigo == null
                ? "Toque em Mostrar código. Depois aprove o mesmo código na configuração do Bino."
                : "Abra a configuração do Bino no celular ou no computador e aprove este código.");
        tCodigo = texto(codigo == null ? "" : codigo.substring(0, 3) + " " + codigo.substring(3), 56, TINTA, true);
        tCodigo.setLetterSpacing(0.12f);
        c.addView(tCodigo, lp(LinearLayout.LayoutParams.MATCH_PARENT, codigo == null ? 0 : LinearLayout.LayoutParams.WRAP_CONTENT, codigo == null ? 0 : 18));
        tCodMsg = texto("", 15, MUDO, false);
        tCodMsg.setMinHeight(dp(22));
        c.addView(tCodMsg, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 12));
        bCodigo = botao(codigo == null ? "Mostrar código" : "Pedir outro código", codigo == null, new View.OnClickListener() { public void onClick(View v) { pedeCodigo(); } });
        c.addView(bCodigo, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(60), 10));
        TextView dig = texto("Digitar o endereço", 15, Color.rgb(62, 139, 255), false);
        dig.setPadding(0, dp(12), 0, dp(4));
        dig.setOnClickListener(new View.OnClickListener() { public void onClick(View v) { digitar = true; codigo = null; desenha(); } });
        c.addView(dig, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 6));
        if (prefs().getString("url", "").length() > 0) {
            Button vol = botao("Cancelar", false, new View.OnClickListener() { public void onClick(View v) { editando = false; codigo = null; desenha(); } });
            c.addView(vol, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(52), 6));
        }
        mostra(c);
        if (codigo != null) { tCodMsg.setText("Esperando a aprovação…"); h.post(consulta); }
    }

    /** Segredo longo, só desta central: o código sozinho não serve para nada. */
    String novoSegredo() {
        byte[] b = new byte[32];
        new java.security.SecureRandom().nextBytes(b);
        return android.util.Base64.encodeToString(b, android.util.Base64.URL_SAFE | android.util.Base64.NO_PADDING | android.util.Base64.NO_WRAP);
    }

    /** POST JSON simples; devolve {código http, corpo} ou null sem rede. */
    String[] posta(String caminho, String json) {
        try {
            HttpURLConnection c = (HttpURLConnection) new URL(Servidor.HOST + caminho).openConnection();
            c.setConnectTimeout(8000);
            c.setReadTimeout(8000);
            c.setDoOutput(true);
            c.setRequestMethod("POST");
            c.setRequestProperty("Content-Type", "application/json");
            c.getOutputStream().write(json.getBytes("UTF-8"));
            int cod = c.getResponseCode();
            java.io.InputStream in = cod < 400 ? c.getInputStream() : c.getErrorStream();
            java.io.ByteArrayOutputStream o = new java.io.ByteArrayOutputStream();
            byte[] buf = new byte[1024];
            int n;
            while (in != null && (n = in.read(buf)) > 0) o.write(buf, 0, n);
            c.disconnect();
            return new String[]{String.valueOf(cod), o.toString("UTF-8")};
        } catch (java.io.IOException e) {
            return null;
        }
    }

    void pedeCodigo() {
        if (conectando) return;
        conectando = true;
        bCodigo.setEnabled(false);
        tCodMsg.setTextColor(MUDO);
        tCodMsg.setText("Pedindo um código…");
        segredo = novoSegredo();
        final String sg = segredo;
        new Thread(new Runnable() {
            public void run() {
                final String[] r = posta("/central/pedir", "{\"segredo\":\"" + sg + "\"}");
                h.post(new Runnable() {
                    public void run() {
                        conectando = false;
                        bCodigo.setEnabled(true);
                        try {
                            if (r == null) { tCodMsg.setTextColor(VERMELHO); tCodMsg.setText("Sem resposta do servidor. Confira a internet da central e tente de novo."); return; }
                            org.json.JSONObject o = new org.json.JSONObject(r[1]);
                            if (!"200".equals(r[0])) { tCodMsg.setTextColor(LARANJA); tCodMsg.setText(o.optString("erro", "Não deu agora.") + "."); return; }
                            codigo = o.getString("codigo");
                            expiraEm = System.currentTimeMillis() + o.optLong("expira_s", 600) * 1000;
                            desenha();
                        } catch (org.json.JSONException e) {
                            tCodMsg.setTextColor(VERMELHO); tCodMsg.setText("O servidor respondeu algo estranho. Tente de novo.");
                        }
                    }
                });
            }
        }).start();
    }

    /** Consulta a cada 3 s enquanto o código aparece na tela. */
    private final Runnable consulta = new Runnable() {
        public void run() {
            if (codigo == null || segredo == null || consultando) return;
            consultando = true;
            final String sg = segredo;
            new Thread(new Runnable() {
                public void run() {
                    final String[] r = posta("/central/consulta", "{\"segredo\":\"" + sg + "\"}");
                    h.post(new Runnable() { public void run() { trataConsulta(r); } });
                }
            }).start();
        }
    };

    private boolean consultando = false;

    void trataConsulta(String[] r) {
        consultando = false;
        h.removeCallbacks(consulta);
        if (codigo == null || tCodMsg == null) return;
        long resta = (expiraEm - System.currentTimeMillis()) / 1000;
        if (r == null) {
            tCodMsg.setTextColor(LARANJA);
            tCodMsg.setText("Sem internet agora. Continuo tentando…");
            h.postDelayed(consulta, 5000);
            return;
        }
        try {
            org.json.JSONObject o = new org.json.JSONObject(r[1]);
            String e = o.optString("estado", "");
            if ("aprovado".equals(e)) {
                String cam = o.optString("caminho", "");
                if (!cam.startsWith("/torque/")) { tCodMsg.setTextColor(VERMELHO); tCodMsg.setText("Resposta inválida do servidor. Peça outro código."); codigo = null; return; }
                prefs().edit().putString("url", Servidor.HOST + cam).apply();
                codigo = null; segredo = null; editando = false;
                tCodMsg.setTextColor(VERDE);
                tCodMsg.setText("Aprovado ✓ Abrindo o painel…");
                bCodigo.setEnabled(false);
                h.postDelayed(new Runnable() { public void run() { desenha(); abrePainel(); } }, 900);
                return;
            }
            if ("recusado".equals(e)) { codigo = null; segredo = null; desenha(); tCodMsg.setTextColor(VERMELHO); tCodMsg.setText("O pedido foi recusado na configuração do Bino."); return; }
            if ("expirado".equals(e) || resta <= 0) { codigo = null; segredo = null; desenha(); tCodMsg.setTextColor(LARANJA); tCodMsg.setText("O código venceu. Toque em Mostrar código para pedir outro."); return; }
            tCodMsg.setTextColor(MUDO);
            tCodMsg.setText("Esperando a aprovação · vale mais " + (resta / 60) + ":" + String.format(java.util.Locale.US, "%02d", resta % 60));
        } catch (org.json.JSONException ex) {
            tCodMsg.setTextColor(LARANJA);
            tCodMsg.setText("Resposta estranha do servidor. Continuo tentando…");
        }
        h.postDelayed(consulta, 3000);
    }

    /* ---------- sem servidor: um campo só e Conectar ---------- */
    void telaConectar() {
        LinearLayout c = cartao();
        cabecalho(c, "Conectar ao seu servidor", "Cole o endereço do Torque que aparece na página do servidor do Bino.");
        eUrl = new EditText(this);
        eUrl.setSingleLine(true);
        eUrl.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        eUrl.setImeOptions(EditorInfo.IME_ACTION_GO);
        eUrl.setTextColor(TINTA);
        eUrl.setTextSize(17);
        eUrl.setHint("https://…/torque/…");
        eUrl.setHintTextColor(Color.rgb(110, 110, 115));
        eUrl.setBackground(fundo(CAMPO, 16));
        eUrl.setPadding(dp(18), 0, dp(18), 0);
        eUrl.setText(prefs().getString("url", ""));
        eUrl.setOnEditorActionListener(new TextView.OnEditorActionListener() {
            public boolean onEditorAction(TextView v, int a, android.view.KeyEvent e) { conecta(); return true; }
        });
        c.addView(eUrl, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(60), 24));
        tMsg = texto("", 15, MUDO, false);
        tMsg.setMinHeight(dp(22));
        c.addView(tMsg, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 10));
        bConectar = botao("Conectar", true, new View.OnClickListener() { public void onClick(View v) { conecta(); } });
        c.addView(bConectar, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(60), 10));
        if (Servidor.HOST.length() > 0) {
            TextView cod = texto("Conectar com um código", 15, Color.rgb(62, 139, 255), false);
            cod.setPadding(0, dp(12), 0, dp(4));
            cod.setOnClickListener(new View.OnClickListener() { public void onClick(View v) { digitar = false; desenha(); } });
            c.addView(cod, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 6));
        }
        if (prefs().getString("url", "").length() > 0) {
            Button vol = botao("Cancelar", false, new View.OnClickListener() { public void onClick(View v) { editando = false; digitar = false; desenha(); } });
            c.addView(vol, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(52), 10));
        }
        mostra(c);
    }

    void msg(String s, int cor) { if (tMsg != null) { tMsg.setText(s); tMsg.setTextColor(cor); } }

    /** Confere o endereço no servidor antes de salvar: assim o erro aparece aqui, e não no painel. */
    void conecta() {
        if (conectando) return;
        final String u = eUrl.getText().toString().trim().replaceAll("/+$", "");
        InputMethodManager im = (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE);
        if (im != null) im.hideSoftInputFromWindow(eUrl.getWindowToken(), 0);
        if (u.length() == 0) { msg("Cole o endereço para continuar.", LARANJA); return; }
        if (!u.matches("https?://[^/\\s]+/torque/[A-Za-z0-9_-]{16,}")) {
            msg("Esse não parece o endereço do Torque. Ele termina em /torque/ seguido de um código longo.", LARANJA);
            return;
        }
        conectando = true;
        bConectar.setText("Conectando…");
        bConectar.setEnabled(false);
        msg("Conferindo o servidor…", MUDO);
        new Thread(new Runnable() {
            public void run() {
                String erro = null;
                try {
                    HttpURLConnection c = (HttpURLConnection) new URL(u.replace("/torque/", "/") + "/app-versao").openConnection();
                    c.setConnectTimeout(8000);
                    c.setReadTimeout(8000);
                    int cod = c.getResponseCode();
                    if (cod == 403 || cod == 404) erro = "O servidor respondeu, mas não aceitou esse código. Copie o endereço de novo.";
                    else if (cod != 200) erro = "O servidor está com problema agora (erro " + cod + "). Tente daqui a pouco.";
                    c.disconnect();
                } catch (java.net.UnknownHostException e) {
                    erro = "Não achei esse servidor. Confira o endereço ou a internet da central.";
                } catch (java.io.IOException e) {
                    erro = "Sem resposta do servidor. Confira a internet da central e tente de novo.";
                }
                final String fim = erro;
                h.post(new Runnable() {
                    public void run() {
                        conectando = false;
                        if (fim != null) {
                            bConectar.setText("Conectar");
                            bConectar.setEnabled(true);
                            msg(fim, VERMELHO);
                            return;
                        }
                        prefs().edit().putString("url", u).apply();
                        bConectar.setText("Conectado ✓");
                        msg("Tudo certo. Abrindo o painel…", VERDE);
                        editando = false;
                        digitar = false;
                        h.postDelayed(new Runnable() { public void run() { desenha(); abrePainel(); } }, 900);
                    }
                });
            }
        }).start();
    }

    /* ---------- com servidor: estado e ajustes do aparelho ---------- */
    /* 0.25: tela inicial enxuta. Só o essencial: está tudo certo? e Abrir painel. O resto fica em Detalhes. */
    private boolean detalhes = false;
    private TextView tResumo;
    private Button bAcao;
    private int acaoAtual = 0;   // 0 nada, 1 permitir localização, 2 parear no Bluetooth, 3 escolher adaptador
    private long semObdDesde = 0;

    void acao() {
        if (acaoAtual == 1 && Build.VERSION.SDK_INT >= 23) requestPermissions(new String[]{android.Manifest.permission.ACCESS_FINE_LOCATION}, 1);
        else if (acaoAtual == 2) { try { startActivity(new Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS)); } catch (Exception e) { escolheAdaptador(); } }
        else if (acaoAtual == 3) escolheAdaptador();
    }

    void mostraAcao(int qual, String texto) {
        acaoAtual = qual;
        if (bAcao == null) return;
        bAcao.setVisibility(qual == 0 ? View.GONE : View.VISIBLE);
        bAcao.setText(texto);
    }

    void telaStatus() {
        LinearLayout c = cartao();
        cabecalho(c, "Bino", null);
        tResumo = texto("", 18, VERDE, false);
        c.addView(tResumo, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 10));
        bAcao = botao("", false, new View.OnClickListener() { public void onClick(View v) { acao(); } });
        bAcao.setVisibility(View.GONE);
        c.addView(bAcao, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(52), 14));
        c.addView(botao("Abrir painel", true, new View.OnClickListener() { public void onClick(View v) { abrePainel(); } }),
                lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(64), 24));
        TextView lk = texto(detalhes ? "Esconder detalhes" : "Detalhes e ajustes", 15, Color.rgb(62, 139, 255), false);
        lk.setPadding(0, dp(14), 0, dp(4));
        lk.setOnClickListener(new View.OnClickListener() { public void onClick(View v) { detalhes = !detalhes; desenha(); } });
        c.addView(lk, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 4));
        tStatus = null; tAdaptador = null; ind = null;
        if (detalhes) {
            ind = new Indicadores(this);
            LinearLayout.LayoutParams pi = lp(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT, 14);
            pi.gravity = Gravity.CENTER_HORIZONTAL;
            c.addView(ind, pi);
            tStatus = texto("", 14, MUDO, false);
            c.addView(tStatus, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 10));
            tAdaptador = texto("", 14, MUDO, false);
            c.addView(tAdaptador, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 2));
            LinearLayout par = new LinearLayout(this);
            par.setOrientation(LinearLayout.HORIZONTAL);
            LinearLayout.LayoutParams m1 = new LinearLayout.LayoutParams(0, dp(52), 1), m2 = new LinearLayout.LayoutParams(0, dp(52), 1);
            m1.rightMargin = dp(6); m2.leftMargin = dp(6);
            par.addView(botao("Adaptador OBD", false, new View.OnClickListener() { public void onClick(View v) { escolheAdaptador(); } }), m1);
            par.addView(botao("Trocar servidor", false, new View.OnClickListener() { public void onClick(View v) { editando = true; detalhes = false; desenha(); } }), m2);
            c.addView(par, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(52), 12));
            tVoz = texto(vozCod == 0 ? "Voz: verificando…" : vozMsg(), 14, MUDO, false);
            tVoz.setOnClickListener(new View.OnClickListener() {
                public void onClick(View v) {
                    if (vozOk) voz.speak("Em 300 metros, vire à direita.", android.speech.tts.TextToSpeech.QUEUE_FLUSH, null);
                    else tVoz.setText(vozMsg());
                }
            });
            c.addView(tVoz, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 12));
            Switch sim = new Switch(this);
            sim.setText("OBD simulado (teste em casa)");
            sim.setTextColor(MUDO);
            sim.setTextSize(14);
            sim.setChecked(prefs().getBoolean("simulado", false));
            sim.setOnCheckedChangeListener(new android.widget.CompoundButton.OnCheckedChangeListener() {
                public void onCheckedChanged(android.widget.CompoundButton x, boolean on) { prefs().edit().putBoolean("simulado", on).apply(); }
            });
            LinearLayout.LayoutParams ps = lp(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT, 8);
            ps.gravity = Gravity.CENTER_HORIZONTAL;
            c.addView(sim, ps);

            final Switch bo = new Switch(this);
            bo.setText("Botão flutuante do Bino");
            bo.setTextColor(MUDO);
            bo.setTextSize(14);
            bo.setChecked(Bolha.ligada(this) && Bolha.pode(this));
            bo.setOnCheckedChangeListener(new android.widget.CompoundButton.OnCheckedChangeListener() {
                public void onCheckedChanged(android.widget.CompoundButton x, boolean on) {
                    prefs().edit().putBoolean("bolha", on).apply();
                    if (on && !Bolha.pode(MainActivity.this)) acaoPasso(P_SOB);
                }
            });
            LinearLayout.LayoutParams pb = lp(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT, 8);
            pb.gravity = Gravity.CENTER_HORIZONTAL;
            c.addView(bo, pb);

            c.addView(texto(textoContatos(), 14, MUDO, false), lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 12));

            TextView rv = texto("Permissões e apps padrão", 15, Color.rgb(62, 139, 255), false);
            rv.setPadding(0, dp(12), 0, dp(4));
            rv.setOnClickListener(new View.OnClickListener() { public void onClick(View v) { revisaPassos(); } });
            c.addView(rv, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 4));
        }
        mostra(c);
        h.removeCallbacks(atualiza);
        h.post(atualiza);
    }

    /* ---------- 0.26: primeiro uso. Um passo por tela, com para que serve e "Agora não". ---------- */
    static final int P_LOC = 0, P_MIC = 1, P_NOT = 2, P_SOB = 3, P_BAT = 4, P_ASS = 5, P_CON = 6, P_INI = 7, N_PASSOS = 8;
    static final String[] P_TIT = {
            "Localização", "Microfone", "Música e ligações na tela", "Botão flutuante",
            "Sempre ligado", "Bino como assistente", "Contatos (opcional)", "Bino como tela inicial (opcional)"};
    static final String[] P_PARA = {
            "Para mostrar onde você está no mapa, traçar rotas, guardar as viagens e avisar das curvas.",
            "Para você falar com o Bino. Ele só ouve quando você toca no microfone ou chama o assistente.",
            "Para mostrar no painel a música que está tocando e quem está ligando. O Bino não guarda nem envia o conteúdo das notificações.",
            "Um botão redondo do Bino por cima de qualquer app. Um toque volta ao painel; dá para arrastar para onde preferir.",
            "Para o Android não fechar o Bino para economizar bateria enquanto a central está ligada. Assim a leitura do carro não para.",
            "Segurar o botão Home (ou o botão de voz, se a central repassar) abre o Bino já ouvindo. Escolha \"Bino\" em \"App assistente\".",
            "Para mostrar o nome de quem liga e ligar pelo painel. Os contatos ficam só na central: nunca vão para o servidor nem para a IA.",
            "O Bino vira a primeira tela da central, com o painel, todos os apps e as configurações da central. Dá para voltar quando quiser."};
    static final String[] P_BOT = {
            "Permitir localização", "Permitir microfone", "Abrir o acesso a notificações", "Permitir o botão flutuante",
            "Deixar sempre ligado", "Escolher o assistente", "Permitir contatos", "Escolher a tela inicial"};

    boolean passoFeito(int p) {
        if (Build.VERSION.SDK_INT < 23 && (p == P_LOC || p == P_MIC || p == P_CON || p == P_SOB || p == P_BAT)) return true;
        try {
            switch (p) {
                case P_LOC: return checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED;
                case P_MIC: return checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED;
                case P_CON: return checkSelfPermission(android.Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED;
                case P_NOT: {
                    String l = android.provider.Settings.Secure.getString(getContentResolver(), "enabled_notification_listeners");
                    return l != null && l.contains(getPackageName());
                }
                case P_SOB: return android.provider.Settings.canDrawOverlays(this);
                case P_BAT: return ((android.os.PowerManager) getSystemService(POWER_SERVICE)).isIgnoringBatteryOptimizations(getPackageName());
                case P_ASS: {
                    String a = android.provider.Settings.Secure.getString(getContentResolver(), "assistant");
                    return a != null && a.contains(getPackageName());
                }
                case P_INI: {
                    Intent q = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME);
                    android.content.pm.ResolveInfo r = getPackageManager().resolveActivity(q, PackageManager.MATCH_DEFAULT_ONLY);
                    return r != null && r.activityInfo != null && getPackageName().equals(r.activityInfo.packageName);
                }
            }
        } catch (Exception ignorado) { }
        return false;
    }

    int bits(String k) { return prefs().getInt(k, 0); }
    void marca(String k, int p) { prefs().edit().putInt(k, bits(k) | (1 << p)).apply(); }

    /** O próximo passo a mostrar, ou -1 quando o primeiro uso acabou. */
    int passoAtual() {
        if (prefs().getBoolean("boasvindas_ok", false)) return -1;
        if (prefs().getString("url", "").length() == 0) return -1;
        for (int p = 0; p < N_PASSOS; p++) if (!passoFeito(p) && (bits("passos_pulados") & (1 << p)) == 0) return p;
        prefs().edit().putBoolean("boasvindas_ok", true).apply();
        return -1;
    }

    void telaPasso(final int p) {
        LinearLayout c = cartao();
        int n = 0, i = 0;
        for (int k = 0; k < N_PASSOS; k++) if (!passoFeito(k) || k == p) { n++; if (k < p) i++; }
        TextView cont = texto("Primeiro uso · passo " + (i + 1) + " de " + n, 13, MUDO, false);
        c.addView(cont, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 0));
        cabecalho(c, P_TIT[p], P_PARA[p]);
        c.addView(botao(P_BOT[p], true, new View.OnClickListener() { public void onClick(View v) { acaoPasso(p); } }),
                lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(60), 22));
        boolean abriu = (bits("passos_abertos") & (1 << p)) != 0;
        TextView agora = texto(abriu ? "Continuar" : "Agora não", 16, Color.rgb(62, 139, 255), false);
        agora.setPadding(0, dp(14), 0, dp(4));
        agora.setOnClickListener(new View.OnClickListener() { public void onClick(View v) { marca("passos_pulados", p); desenha(); } });
        c.addView(agora, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 6));
        TextView tudo = texto("Pular o resto · dá para rever em Detalhes", 13, MUDO, false);
        tudo.setPadding(0, dp(10), 0, 0);
        tudo.setOnClickListener(new View.OnClickListener() { public void onClick(View v) { prefs().edit().putBoolean("boasvindas_ok", true).apply(); desenha(); } });
        c.addView(tudo, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 4));
        mostra(c);
    }

    void acaoPasso(int p) {
        marca("passos_abertos", p);
        String pkg = "package:" + getPackageName();
        switch (p) {
            case P_LOC: if (Build.VERSION.SDK_INT >= 23) requestPermissions(new String[]{android.Manifest.permission.ACCESS_FINE_LOCATION}, 1); break;
            case P_MIC: if (Build.VERSION.SDK_INT >= 23) requestPermissions(new String[]{android.Manifest.permission.RECORD_AUDIO}, 2); break;
            case P_CON: if (Build.VERSION.SDK_INT >= 23) requestPermissions(new String[]{android.Manifest.permission.READ_CONTACTS}, 3); break;
            case P_NOT: abreAjuste("android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS", null); break;
            case P_SOB: prefs().edit().putBoolean("bolha", true).apply(); abreAjuste(android.provider.Settings.ACTION_MANAGE_OVERLAY_PERMISSION, pkg); break;
            case P_BAT:
                if (!abreAjuste(android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, pkg))
                    abreAjuste(android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS, null);
                break;
            case P_ASS:
                if (!abreAjuste("android.settings.VOICE_INPUT_SETTINGS", null) && !abreAjuste("android.settings.MANAGE_DEFAULT_APPS_SETTINGS", null))
                    abreAjuste(android.provider.Settings.ACTION_SETTINGS, null);
                break;
            case P_INI: InicioActivity.escolheTelaInicial(this); break;
        }
    }

    boolean abreAjuste(String acao, String dado) {
        try {
            Intent i = new Intent(acao);
            if (dado != null) i.setData(android.net.Uri.parse(dado));
            startActivity(i);
            return true;
        } catch (Exception e) { return false; }
    }

    void revisaPassos() {
        prefs().edit().putBoolean("boasvindas_ok", false).putInt("passos_pulados", 0).putInt("passos_abertos", 0).apply();
        detalhes = false;
        if (passoAtual() < 0) android.widget.Toast.makeText(this, "Tudo já está permitido.", android.widget.Toast.LENGTH_SHORT).show();
        desenha();
    }

    /** Só conta os contatos do Android da central: não lê nomes nem números, nada sai do aparelho. */
    String textoContatos() {
        if (!passoFeito(P_CON)) return "Contatos: não permitido (opcional)";
        android.database.Cursor cur = null;
        try {
            cur = getContentResolver().query(android.provider.ContactsContract.Contacts.CONTENT_URI, new String[]{android.provider.ContactsContract.Contacts._ID}, null, null, null);
            int n = cur == null ? 0 : cur.getCount();
            if (n == 0) return "Contatos no Android da central: 0. Os contatos do celular devem estar só no app de Bluetooth da central.";
            return "Contatos no Android da central: " + n;
        } catch (Exception e) {
            return "Contatos: não consegui contar";
        } finally { if (cur != null) cur.close(); }
    }

    /** Uma frase só: tudo certo, ou o único problema que importa agora, com o botão que resolve. */
    void resumo() {
        if (tResumo == null) return;
        long agora = System.currentTimeMillis();
        long seg = ObdService.ultimaLeitura == 0 ? -1 : (agora - ObdService.ultimaLeitura) / 1000;
        boolean semGps = Build.VERSION.SDK_INT >= 23 && checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED;
        String st = ObdService.status == null ? "" : ObdService.status;
        if (ObdService.obdOk) semObdDesde = 0; else if (semObdDesde == 0) semObdDesde = agora;
        boolean demorando = semObdDesde > 0 && agora - semObdDesde > 20000;
        if (prefs().getBoolean("simulado", false)) { tResumo.setTextColor(LARANJA); tResumo.setText("● OBD simulado ligado"); mostraAcao(0, ""); }
        else if (semGps) { tResumo.setTextColor(LARANJA); tResumo.setText("● Falta permitir a localização da central"); mostraAcao(1, "Permitir localização"); }
        else if (st.startsWith("nenhum adaptador")) { tResumo.setTextColor(LARANJA); tResumo.setText("● Nenhum adaptador OBD pareado no Bluetooth"); mostraAcao(2, "Parear o adaptador no Bluetooth"); }
        else if (ObdService.obdOk && seg >= 0 && seg < 30) { tResumo.setTextColor(VERDE); tResumo.setText("● Tudo certo, lendo o carro"); mostraAcao(0, ""); }
        else if (ObdService.obdOk) { tResumo.setTextColor(LARANJA); tResumo.setText("● Adaptador conectado, esperando leituras"); mostraAcao(0, ""); }
        else if (demorando) { tResumo.setTextColor(LARANJA); tResumo.setText("● Não consegui falar com o adaptador OBD. O carro está ligado?"); mostraAcao(3, "Escolher o adaptador"); }
        else { tResumo.setTextColor(MUDO); tResumo.setText("● Procurando o adaptador OBD…"); mostraAcao(0, ""); }
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] p, int[] r) {
        // Reinicia o serviço para ligar o GPS com a permissão nova.
        stopService(new Intent(this, ObdService.class));
        startService(new Intent(this, ObdService.class));
        desenha();
    }

    void abreSeConfigurado() {
        if (!jaAbriu && prefs().getString("url", "").length() > 0) {
            jaAbriu = true;
            h.postDelayed(new Runnable() { public void run() { abrePainel(); } }, 1500);
        }
    }

    void abrePainel() {
        if (prefs().getString("url", "").length() == 0) { editando = true; desenha(); return; }
        startActivity(new Intent(this, PainelActivity.class));
    }

    void escolheAdaptador() {
        BluetoothAdapter ba = BluetoothAdapter.getDefaultAdapter();
        if (ba == null) { tAdaptador.setText("Esta central não tem Bluetooth."); return; }
        final List<BluetoothDevice> lista = new ArrayList<BluetoothDevice>(ba.getBondedDevices());
        if (lista.isEmpty()) { tAdaptador.setText("Nenhum aparelho pareado. Pareie o adaptador OBD no Bluetooth da central."); return; }
        String[] nomes = new String[lista.size()];
        for (int i = 0; i < lista.size(); i++) nomes[i] = lista.get(i).getName() + "  ·  " + lista.get(i).getAddress();
        new AlertDialog.Builder(this).setTitle("Adaptador OBD").setItems(nomes, new DialogInterface.OnClickListener() {
            public void onClick(DialogInterface d, int i) {
                prefs().edit().putString("mac", lista.get(i).getAddress()).putString("nome", lista.get(i).getName()).apply();
            }
        }).show();
    }

    @Override
    protected void onResume() {
        super.onResume();
        Bolha.esconde(this);
        if (prefs().getString("url", "").length() > 0 && !editando) desenha();
        h.post(atualiza);
        if (codigo != null) h.post(consulta);
    }

    @Override
    protected void onPause() { super.onPause(); h.removeCallbacks(atualiza); h.removeCallbacks(consulta); Bolha.mostra(this); }

    private android.speech.tts.TextToSpeech voz;
    private boolean vozOk = false;
    private int vozCod = 0;

    private String vozMsg() {
        if (vozOk) return "Voz em português pronta · toque para testar";
        if (vozCod == -99) return "Voz indisponível: instale o Google Text-to-Speech (Play Store) e reabra o app.";
        return "Voz sem português: em Saída de texto para voz, baixe a voz em português do Brasil.";
    }

    @Override
    protected void onDestroy() {
        if (voz != null) voz.shutdown();
        super.onDestroy();
    }
}
