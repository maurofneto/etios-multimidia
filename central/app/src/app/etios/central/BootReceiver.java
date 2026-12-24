package app.etios.central;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** Ao ligar a central: sobe o serviço do OBD e abre o painel. */
public class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent i) {
        c.startService(new Intent(c, ObdService.class));
        if (!Intent.ACTION_MY_PACKAGE_REPLACED.equals(i.getAction())) {
            Intent a = new Intent(c, MainActivity.class);
            a.putExtra("auto", true);
            a.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            c.startActivity(a);
        }
    }
}
