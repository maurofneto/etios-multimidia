package app.etios.central;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

/** 0.26: o Bino como assistente da central. Segurar Home (ou o botão de voz) abre o painel já ouvindo. */
public class AssistenteActivity extends Activity {
    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        Intent i;
        if (ObdService.prefs(this).getString("url", "").length() == 0) i = new Intent(this, MainActivity.class);
        else { i = new Intent(this, PainelActivity.class); i.putExtra("bino_acao", "ouvir"); }
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        startActivity(i);
        finish();
    }
}
