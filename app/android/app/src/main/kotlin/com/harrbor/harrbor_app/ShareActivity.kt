package com.harrbor.harrbor_app

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import android.widget.Toast
import kotlin.concurrent.thread

/**
 * Harrbor in Android's share menu. Pictures are sent at once, the way Automation's
 * settings say, and nothing opens. Whatever needs a question goes on to
 * [ShareSheetActivity].
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Rotated while it copies: the first one goes on.
        if (savedInstanceState != null) return finish()
        // Nothing to see here; touches belong to the app behind.
        window.addFlags(
            WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
        )
        val choice = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            intent.getStringExtra(Intent.EXTRA_SHORTCUT_ID)
        } else {
            null
        }
        thread {
            val uris = SharedFiles.of(this, intent)
            val plan = if (uris.isNotEmpty() && uris.all { SharedFiles.isPicture(this, it, intent) }) {
                Outbox.plan(this, choice)
            } else {
                null
            }
            if (plan != null) ShareShortcuts.used(this, choice)
            val kept = if (plan == null) 0 else uris.count { Outbox.add(this, it, intent, plan, choice) }
            runOnUiThread {
                if (plan == null) {
                    ask()
                } else {
                    if (kept > 0) SendJob.start(this)
                    val where = plan.albumName.ifEmpty { "Photos" }
                    val what = if (kept == 1) "1 picture" else "$kept pictures"
                    say(if (kept == 0) "These pictures could not be read." else "Sending $what to $where")
                }
                finish()
                @Suppress("DEPRECATION")
                overridePendingTransition(0, 0)
            }
        }
    }

    private fun say(text: String) =
        Toast.makeText(applicationContext, text, Toast.LENGTH_SHORT).show()

    /** The same request, with the right to read what was shared. */
    private fun ask() = startActivity(
        Intent(intent)
            .setClass(this, ShareSheetActivity::class.java)
            .setFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
    )

    companion object {
        const val PICK = "com.harrbor.harrbor_app.PICK"
    }
}
