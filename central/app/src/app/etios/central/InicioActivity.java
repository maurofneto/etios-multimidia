package app.etios.central;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.provider.Settings;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.BaseAdapter;
import android.widget.GridView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/**
 * 0.26: tela inicial do Bino (opcional, a pessoa escolhe no sistema). Nada fica preso:
 * sempre mostra todos os apps, o atalho para as configurações da central e como voltar à tela inicial de antes.
 */
public class InicioActivity extends Activity {
    static final int FUNDO = Color.rgb(11, 11, 12), CARTAO = Color.rgb(28, 28, 30), TINTA = Color.rgb(245, 245, 247),
            MUDO = Color.rgb(161, 161, 166), AZUL = Color.rgb(10, 111, 224);
    private final Handler h = new Handler();
    private final List<ResolveInfo> apps = new ArrayList<ResolveInfo>();
    private BaseAdapter ad;

    int dp(int x) { return Math.round(x * getResources().getDisplayMetrics().density); }

    TextView botao(String s, boolean principal, View.OnClickListener l) {
        TextView b = new TextView(this);
        b.setText(s);
        b.setTextSize(principal ? 20 : 16);
        b.setTypeface(Typeface.DEFAULT, principal ? Typeface.BOLD : Typeface.NORMAL);
        b.setTextColor(principal ? Color.WHITE : TINTA);
        b.setGravity(Gravity.CENTER);
        GradientDrawable g = new GradientDrawable();
        g.setCornerRadius(dp(26));
        g.setColor(principal ? AZUL : CARTAO);
        b.setBackground(g);
        b.setOnClickListener(l);
        return b;
    }

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        LinearLayout raiz = new LinearLayout(this);
        raiz.setOrientation(LinearLayout.VERTICAL);
        raiz.setBackgroundColor(FUNDO);
        raiz.setPadding(dp(20), dp(16), dp(20), dp(8));

        LinearLayout topo = new LinearLayout(this);
        topo.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams a = new LinearLayout.LayoutParams(0, dp(64), 2); a.rightMargin = dp(10);
        topo.addView(botao("Abrir o painel do Bino", true, new View.OnClickListener() { public void onClick(View v) { painel(); } }), a);
        LinearLayout.LayoutParams c = new LinearLayout.LayoutParams(0, dp(64), 1);
        topo.addView(botao("Configurações da central", false, new View.OnClickListener() { public void onClick(View v) { abre(new Intent(Settings.ACTION_SETTINGS)); } }), c);
        raiz.addView(topo, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(64)));

        TextView t = new TextView(this);
        t.setText("Todos os apps");
        t.setTextColor(MUDO);
        t.setTextSize(14);
        t.setPadding(dp(4), dp(14), 0, dp(6));
        raiz.addView(t);

        GridView g = new GridView(this);
        g.setNumColumns(GridView.AUTO_FIT);
        g.setColumnWidth(dp(108));
        g.setVerticalSpacing(dp(6));
        g.setStretchMode(GridView.STRETCH_COLUMN_WIDTH);
        ad = new BaseAdapter() {
            public int getCount() { return apps.size(); }
            public Object getItem(int i) { return apps.get(i); }
            public long getItemId(int i) { return i; }
            public View getView(int i, View conv, ViewGroup pai) {
                LinearLayout l = conv instanceof LinearLayout ? (LinearLayout) conv : null;
                if (l == null) {
                    l = new LinearLayout(InicioActivity.this);
                    l.setOrientation(LinearLayout.VERTICAL);
                    l.setGravity(Gravity.CENTER_HORIZONTAL);
                    l.setPadding(dp(4), dp(8), dp(4), dp(8));
                    ImageView im = new ImageView(InicioActivity.this);
                    l.addView(im, new LinearLayout.LayoutParams(dp(52), dp(52)));
                    TextView tx = new TextView(InicioActivity.this);
                    tx.setTextColor(TINTA); tx.setTextSize(13); tx.setGravity(Gravity.CENTER);
                    tx.setMaxLines(2); tx.setPadding(0, dp(6), 0, 0);
                    l.addView(tx, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
                }
                ResolveInfo r = apps.get(i);
                PackageManager pm = getPackageManager();
                Drawable ic = null; CharSequence nome = "";
                try { ic = r.loadIcon(pm); nome = r.loadLabel(pm); } catch (Exception ignorado) { }
                ((ImageView) l.getChildAt(0)).setImageDrawable(ic);
                ((TextView) l.getChildAt(1)).setText(nome);
                return l;
            }
        };
        g.setAdapter(ad);
        g.setOnItemClickListener(new android.widget.AdapterView.OnItemClickListener() {
            public void onItemClick(android.widget.AdapterView<?> p, View v, int i, long id) {
                ResolveInfo r = apps.get(i);
                Intent x = new Intent(Intent.ACTION_MAIN);
                x.addCategory(Intent.CATEGORY_LAUNCHER);
                x.setComponent(new ComponentName(r.activityInfo.packageName, r.activityInfo.name));
                x.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED);
                abre(x);
            }
        });
        raiz.addView(g, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));

        TextView volta = new TextView(this);
        volta.setText("Voltar para a tela inicial de antes");
        volta.setTextColor(Color.rgb(62, 139, 255));
        volta.setTextSize(14);
        volta.setGravity(Gravity.CENTER);
        volta.setPadding(0, dp(10), 0, dp(6));
        volta.setOnClickListener(new View.OnClickListener() { public void onClick(View v) { escolheTelaInicial(InicioActivity.this); } });
        raiz.addView(volta);
        setContentView(raiz);
        carregaApps();
    }

    /** Abre a escolha de tela inicial do sistema (com reservas, para nunca ficar sem saída). */
    static void escolheTelaInicial(Activity a) {
        String[] tentativas = {"android.settings.HOME_SETTINGS", "android.settings.MANAGE_DEFAULT_APPS_SETTINGS", Settings.ACTION_APPLICATION_SETTINGS, Settings.ACTION_SETTINGS};
        for (String t : tentativas) {
            try { a.startActivity(new Intent(t).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); return; } catch (Exception ignorado) { }
        }
    }

    void carregaApps() {
        new Thread(new Runnable() { public void run() {
            final PackageManager pm = getPackageManager();
            Intent q = new Intent(Intent.ACTION_MAIN);
            q.addCategory(Intent.CATEGORY_LAUNCHER);
            final List<ResolveInfo> l = new ArrayList<ResolveInfo>(pm.queryIntentActivities(q, 0));
            Collections.sort(l, new Comparator<ResolveInfo>() {
                public int compare(ResolveInfo x, ResolveInfo y) { return String.valueOf(x.loadLabel(pm)).compareToIgnoreCase(String.valueOf(y.loadLabel(pm))); }
            });
            h.post(new Runnable() { public void run() { apps.clear(); apps.addAll(l); ad.notifyDataSetChanged(); } });
        } }).start();
    }

    void painel() {
        Intent i = new Intent(this, ObdService.prefs(this).getString("url", "").length() == 0 ? MainActivity.class : PainelActivity.class);
        abre(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP));
    }

    void abre(Intent i) { try { startActivity(i); } catch (Exception ignorado) { } }

    @Override
    protected void onResume() { super.onResume(); Bolha.esconde(this); }

    @Override
    protected void onPause() { super.onPause(); Bolha.mostra(this); }

    @Override
    public void onBackPressed() { /* é a tela inicial: voltar não sai daqui */ }
}
