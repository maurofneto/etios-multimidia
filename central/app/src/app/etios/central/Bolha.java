package app.etios.central;

import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.graphics.PixelFormat;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.IBinder;
import android.provider.Settings;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.ImageView;

/** 0.26: botão flutuante do Bino por cima dos outros apps. Toque abre o painel; arraste para mudar de lugar. */
public class Bolha extends Service {
    private WindowManager wm;
    private ImageView v;
    private WindowManager.LayoutParams p;

    static boolean pode(Context c) { return Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(c); }
    static boolean ligada(Context c) { return ObdService.prefs(c).getBoolean("bolha", false); }

    /** Mostra quando o Bino sai da frente (se ligada e permitida). */
    static void mostra(Context c) {
        if (!ligada(c) || !pode(c)) return;
        if (ObdService.prefs(c).getString("url", "").length() == 0) return;
        try { c.startService(new Intent(c, Bolha.class)); } catch (Exception ignorado) { }
    }

    static void esconde(Context c) { try { c.stopService(new Intent(c, Bolha.class)); } catch (Exception ignorado) { } }

    int dp(int x) { return Math.round(x * getResources().getDisplayMetrics().density); }

    @Override
    public void onCreate() {
        super.onCreate();
        if (!pode(this)) { stopSelf(); return; }
        wm = (WindowManager) getSystemService(WINDOW_SERVICE);
        v = new ImageView(this);
        try { v.setImageDrawable(getPackageManager().getApplicationIcon(getPackageName())); } catch (Exception ignorado) { }
        GradientDrawable fundo = new GradientDrawable();
        fundo.setShape(GradientDrawable.OVAL);
        fundo.setColor(0xEE1C1C1E);
        fundo.setStroke(dp(2), 0xFF0A84FF);
        v.setBackground(fundo);
        v.setPadding(dp(8), dp(8), dp(8), dp(8));
        v.setContentDescription("Abrir o Bino");
        int tipo = Build.VERSION.SDK_INT >= 26 ? 2038 /* TYPE_APPLICATION_OVERLAY */ : WindowManager.LayoutParams.TYPE_PHONE;
        p = new WindowManager.LayoutParams(dp(64), dp(64), tipo,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS, PixelFormat.TRANSLUCENT);
        p.gravity = Gravity.TOP | Gravity.START;
        p.x = ObdService.prefs(this).getInt("bolha_x", dp(16));
        p.y = ObdService.prefs(this).getInt("bolha_y", dp(120));
        v.setOnTouchListener(new View.OnTouchListener() {
            float ix, iy; int px, py; boolean moveu;
            public boolean onTouch(View x, MotionEvent e) {
                switch (e.getAction()) {
                    case MotionEvent.ACTION_DOWN: ix = e.getRawX(); iy = e.getRawY(); px = p.x; py = p.y; moveu = false; return true;
                    case MotionEvent.ACTION_MOVE:
                        float dx = e.getRawX() - ix, dy = e.getRawY() - iy;
                        if (Math.abs(dx) > dp(6) || Math.abs(dy) > dp(6)) moveu = true;
                        if (moveu) { p.x = px + (int) dx; p.y = py + (int) dy; try { wm.updateViewLayout(v, p); } catch (Exception ignorado) { } }
                        return true;
                    case MotionEvent.ACTION_UP:
                        if (moveu) ObdService.prefs(Bolha.this).edit().putInt("bolha_x", p.x).putInt("bolha_y", p.y).apply();
                        else abrePainel();
                        return true;
                }
                return false;
            }
        });
        try { wm.addView(v, p); } catch (Exception e) { v = null; stopSelf(); }
    }

    void abrePainel() {
        Intent i = new Intent(this, PainelActivity.class);
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        startActivity(i);
    }

    @Override
    public void onDestroy() {
        if (v != null && wm != null) { try { wm.removeView(v); } catch (Exception ignorado) { } }
        v = null;
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent i) { return null; }
}
