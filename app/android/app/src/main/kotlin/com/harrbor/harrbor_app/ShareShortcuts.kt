package com.harrbor.harrbor_app

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Log

/**
 * The most used choices, in the top row of Android's share menu. Android decides
 * the order there, by how often each one is used.
 */
object ShareShortcuts {
    private const val PICTURE = "com.harrbor.harrbor_app.PICTURE"

    /** Opens the sheet, also when Automation is set to send at once. */
    private const val ASK = "ask"
    private val CHOICES = listOf("save" to "Add to Photos", "upscale_reduce" to "Upscale", ASK to "Choose where")

    fun offer(context: Context) {
        // Older phones have no such row.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val manager = context.getSystemService(ShortcutManager::class.java) ?: return
        val offered = CHOICES.map { (id, label) ->
            ShortcutInfo.Builder(context, id)
                .setShortLabel(label)
                .setIcon(Icon.createWithResource(context, R.drawable.launcher_night))
                .setCategories(setOf(PICTURE))
                .setLongLived(true)
                // Android shows them in the icon's own menu too; there you pick the
                // pictures first. (Hiding them there hides them from sharing.)
                .setIntent(
                    Intent(ShareActivity.PICK)
                        .setClass(context, ShareActivity::class.java)
                        .putExtra(Intent.EXTRA_SHORTCUT_ID, id),
                )
                .build()
        }
        if (!manager.setDynamicShortcuts(offered)) Log.w("HarrborShare", "Android did not take the choices")
    }

    fun used(context: Context, choice: String?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        if (CHOICES.none { it.first == choice }) return
        context.getSystemService(ShortcutManager::class.java)?.reportShortcutUsed(choice)
    }
}
