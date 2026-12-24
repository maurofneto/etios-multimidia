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
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;

import java.util.ArrayList;
import java.util.List;

/** Tela de status e configuração. A interface é montada em código (sem XML). */
public class MainActivity extends Activity {
    private TextView tStatus, tAdaptador;
    private Indicadores ind;
    private EditText eUrl;
    private final Handler h = new Handler();
    private boolean jaAbriu = false;

    private final Runnable atualiza = new Runnable() {
        public void run() {
            long seg = ObdService.ultimaLeitura == 0 ? -1 : (System.currentTimeMillis() - ObdService.ultimaLeitura) / 1000;
            ind.atualiza();
            tStatus.setText((ObdService.obdOk ? "● " : "○ ") + ObdService.status
                    + "\nÚltima leitura: " + (seg < 0 ? "nenhuma" : "há " + seg + " s")
                    + "\nEnviadas: " + ObdService.enviadas + "   ·   Na fila: " + ObdService.fila);
            tStatus.setTextColor(ObdService.obdOk ? Color.rgb(48, 209, 88) : Color.rgb(255, 159, 10));
            tAdaptador.setText("Adaptador: " + (ObdService.adaptador.length() > 0 ? ObdService.adaptador : prefs().getString("nome", "automático")));
            h.postDelayed(this, 1000);
        }
    };

    SharedPreferences prefs() { return ObdService.prefs(this); }

    int dp(int v) { return (int) (v * getResources().getDisplayMetrics().density); }

    TextView texto(String s, int sp, boolean negrito) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(Color.rgb(245, 245, 247));
        if (negrito) t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setPadding(0, dp(6), 0, dp(6));
        return t;
    }

    Button botao(String s, int cor, View.OnClickListener l) {
        Button b = new Button(this);
        b.setText(s);
        b.setTextSize(18);
        b.setAllCaps(false);
        b.setTextColor(Color.WHITE);
        b.setBackgroundColor(cor);
        b.setMinHeight(dp(64));
        b.setOnClickListener(l);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(72), 1);
        lp.setMargins(dp(6), dp(6), dp(6), dp(6));
        b.setLayoutParams(lp);
        return b;
    }

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        LinearLayout col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setBackgroundColor(Color.rgb(11, 11, 12));
        col.setPadding(dp(28), dp(20), dp(28), dp(20));

        col.addView(texto("Etios · conexão com o homelab", 26, true));
        ind = new Indicadores(this);
        col.addView(ind, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        tStatus = texto("", 18, false);
        col.addView(tStatus);
        tAdaptador = texto("", 16, false);
        tAdaptador.setTextColor(Color.rgb(161, 161, 166));
        col.addView(tAdaptador);

        col.addView(texto("Endereço do receptor (o link do Torque, com o token)", 15, false));
        eUrl = new EditText(this);
        eUrl.setSingleLine(true);
        eUrl.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        eUrl.setTextColor(Color.WHITE);
        eUrl.setHint("https://seu-dominio.exemplo/torque/…");
        eUrl.setHintTextColor(Color.rgb(99, 99, 102));
        eUrl.setText(prefs().getString("url", ""));
        col.addView(eUrl);

        LinearLayout l1 = new LinearLayout(this);
        l1.addView(botao("Salvar endereço", Color.rgb(44, 44, 46), new View.OnClickListener() {
            public void onClick(View v) { prefs().edit().putString("url", eUrl.getText().toString().trim()).apply(); }
        }));
        l1.addView(botao("Escolher adaptador", Color.rgb(44, 44, 46), new View.OnClickListener() {
            public void onClick(View v) { escolheAdaptador(); }
        }));
        col.addView(l1);

        Switch sim = new Switch(this);
        sim.setText("OBD simulado (teste em casa, sem o carro)");
        sim.setTextColor(Color.rgb(245, 245, 247));
        sim.setTextSize(16);
        sim.setPadding(0, dp(10), 0, dp(10));
        sim.setChecked(prefs().getBoolean("simulado", false));
        sim.setOnCheckedChangeListener(new android.widget.CompoundButton.OnCheckedChangeListener() {
            public void onCheckedChanged(android.widget.CompoundButton c, boolean on) { prefs().edit().putBoolean("simulado", on).apply(); }
        });
        col.addView(sim);

        LinearLayout l2 = new LinearLayout(this);
        l2.addView(botao("Abrir painel", Color.rgb(10, 132, 255), new View.OnClickListener() {
            public void onClick(View v) { abrePainel(); }
        }));
        col.addView(l2);

        // Voz dos avisos de curva (TextToSpeech do Android): estado e teste
        tVoz = texto("Voz: verificando…", 16, false);
        col.addView(tVoz);
        LinearLayout l3 = new LinearLayout(this);
        l3.addView(botao("Testar voz", Color.rgb(44, 44, 46), new View.OnClickListener() {
            public void onClick(View v) {
                if (vozOk) voz.speak("Em 300 metros, vire à direita.", android.speech.tts.TextToSpeech.QUEUE_FLUSH, null);
                else tVoz.setText(vozMsg());
            }
        }));
        col.addView(l3);
        voz = new android.speech.tts.TextToSpeech(this, new android.speech.tts.TextToSpeech.OnInitListener() {
            public void onInit(int st) {
                vozCod = st == android.speech.tts.TextToSpeech.SUCCESS ? voz.setLanguage(new java.util.Locale("pt", "BR")) : -99;
                vozOk = vozCod >= 0;
                tVoz.setText(vozMsg());
            }
        });

        ScrollView sv = new ScrollView(this);
        sv.setBackgroundColor(Color.rgb(11, 11, 12));
        sv.addView(col);
        setContentView(sv);

        if (Build.VERSION.SDK_INT >= 23 && checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{android.Manifest.permission.ACCESS_FINE_LOCATION}, 1);
        }
        startService(new Intent(this, ObdService.class));
        if (getIntent().getBooleanExtra("auto", false)) abreSeConfigurado();
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] p, int[] r) {
        // Reinicia o serviço para ligar o GPS com a permissão nova.
        stopService(new Intent(this, ObdService.class));
        startService(new Intent(this, ObdService.class));
    }

    void abreSeConfigurado() {
        if (!jaAbriu && prefs().getString("url", "").length() > 0) {
            jaAbriu = true;
            h.postDelayed(new Runnable() { public void run() { abrePainel(); } }, 1500);
        }
    }

    void abrePainel() {
        String u = prefs().getString("url", "");
        if (u.length() == 0) { tStatus.setText("Salve o endereço do receptor primeiro."); return; }
        startActivity(new Intent(this, PainelActivity.class));
    }

    void escolheAdaptador() {
        BluetoothAdapter ba = BluetoothAdapter.getDefaultAdapter();
        if (ba == null) { tAdaptador.setText("Esta central não tem Bluetooth."); return; }
        final List<BluetoothDevice> lista = new ArrayList<BluetoothDevice>(ba.getBondedDevices());
        if (lista.isEmpty()) { tAdaptador.setText("Nenhum aparelho pareado. Pareie o adaptador OBD nas configurações de Bluetooth da central."); return; }
        String[] nomes = new String[lista.size()];
        for (int i = 0; i < lista.size(); i++) nomes[i] = lista.get(i).getName() + "  ·  " + lista.get(i).getAddress();
        new AlertDialog.Builder(this).setTitle("Adaptador OBD").setItems(nomes, new DialogInterface.OnClickListener() {
            public void onClick(DialogInterface d, int i) {
                prefs().edit().putString("mac", lista.get(i).getAddress()).putString("nome", lista.get(i).getName()).apply();
            }
        }).show();
    }

    @Override
    protected void onResume() { super.onResume(); h.post(atualiza); }

    @Override
    protected void onPause() { super.onPause(); h.removeCallbacks(atualiza); }

    private android.speech.tts.TextToSpeech voz;
    private android.widget.TextView tVoz;
    private boolean vozOk = false;
    private int vozCod = 0;

    private String vozMsg() {
        if (vozOk) return "Voz: OK (português do Brasil)";
        if (vozCod == -99) return "Voz indisponível: instale o Google Text-to-Speech (Play Store) e reabra o app.";
        return "Voz sem português: nas configurações do Android, em Saída de texto para voz, baixe a voz em português do Brasil.";
    }

    @Override
    protected void onDestroy() {
        if (voz != null) voz.shutdown();
        super.onDestroy();
    }
}
