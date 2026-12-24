package app.etios.central;

import android.app.Notification;
import android.app.PendingIntent;
import android.os.Bundle;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Libera a leitura das sessões de mídia e, a partir do 0.10, percebe ligações:
 * quando o app de telefone (da central ou do celular espelhado) mostra uma notificação de chamada,
 * o painel recebe nome, estado e os botões que essa notificação oferecer (atender, recusar, desligar).
 * Nada é gravado: fica só na memória enquanto a notificação existir.
 */
public class Notificacoes extends NotificationListenerService {
    static volatile String chamadaJson = "{\"ativa\":false}";
    static volatile StatusBarNotification chamadaSbn = null;
    // diagnóstico sem conteúdo: só pacote, categoria e se é contínua (para saber o que a central publica)
    static final java.util.LinkedList<String> diag = new java.util.LinkedList<String>();

    static boolean pareceChamada(StatusBarNotification s) {
        Notification n = s.getNotification();
        if (Notification.CATEGORY_CALL.equals(n.category)) return true;
        String p = s.getPackageName().toLowerCase();
        boolean appTel = p.contains("dialer") || p.contains("incallui") || p.contains("telecom") || p.contains("phone")
                || p.contains("bluetooth") || p.contains(".bt") || p.contains("btphone") || p.contains("hfp");
        if (!appTel) return false;
        String t = texto(n).toLowerCase();
        return t.contains("chamada") || t.contains("ligação") || t.contains("ligando") || t.contains("call")
                || t.contains("incoming") || t.contains("recebendo") || n.fullScreenIntent != null;
    }

    static String texto(Notification n) {
        Bundle e = n.extras;
        if (e == null) return "";
        CharSequence a = e.getCharSequence(Notification.EXTRA_TITLE), b = e.getCharSequence(Notification.EXTRA_TEXT);
        return (a == null ? "" : a.toString()) + " " + (b == null ? "" : b.toString());
    }

    @Override
    public void onNotificationPosted(StatusBarNotification s) {
        try {
            Notification n = s.getNotification();
            synchronized (diag) {
                diag.addFirst(s.getPackageName() + "|" + n.category + "|" + ((n.flags & Notification.FLAG_ONGOING_EVENT) != 0));
                while (diag.size() > 15) diag.removeLast();
            }
            if (!pareceChamada(s)) return;
            Bundle e = n.extras;
            CharSequence tit = e == null ? null : e.getCharSequence(Notification.EXTRA_TITLE);
            CharSequence txt = e == null ? null : e.getCharSequence(Notification.EXTRA_TEXT);
            boolean emCurso = (e != null && e.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER)) || ((n.flags & Notification.FLAG_ONGOING_EVENT) != 0 && n.fullScreenIntent == null);
            JSONObject o = new JSONObject();
            o.put("ativa", true);
            o.put("estado", emCurso ? "em_chamada" : "tocando");
            o.put("nome", tit == null ? "" : tit.toString());
            o.put("texto", txt == null ? "" : txt.toString());
            o.put("desde", n.when);
            o.put("app", s.getPackageName());
            JSONArray ac = new JSONArray();
            if (n.actions != null) for (Notification.Action a : n.actions) ac.put(a.title == null ? "" : a.title.toString());
            o.put("acoes", ac);
            chamadaSbn = s;
            chamadaJson = o.toString();
        } catch (Exception ignorado) { }
    }

    @Override
    public void onNotificationRemoved(StatusBarNotification s) {
        StatusBarNotification c = chamadaSbn;
        if (c != null && c.getKey().equals(s.getKey())) { chamadaSbn = null; chamadaJson = "{\"ativa\":false}"; }
    }

    /** Toca o botão i da notificação de chamada (o texto do botão vem em "acoes"). */
    static boolean acao(int i) {
        StatusBarNotification c = chamadaSbn;
        if (c == null) return false;
        Notification.Action[] a = c.getNotification().actions;
        if (a == null || i < 0 || i >= a.length || a[i].actionIntent == null) return false;
        try { a[i].actionIntent.send(); return true; } catch (PendingIntent.CanceledException e) { return false; }
    }

    /** Abre a tela de chamada do próprio app de telefone. */
    static boolean abrir() {
        StatusBarNotification c = chamadaSbn;
        if (c == null || c.getNotification().contentIntent == null) return false;
        try { c.getNotification().contentIntent.send(); return true; } catch (PendingIntent.CanceledException e) { return false; }
    }

    static String diagJson() {
        JSONArray a = new JSONArray();
        synchronized (diag) { for (String x : diag) a.put(x); }
        return a.toString();
    }
}
