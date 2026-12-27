package com.harrbor.harrbor_app

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build

/**
 * The most used choices, in the top row of Android's share menu. Android decides
 * the order there, by how often each one is used.
 */
object ShareShortcuts {
    private const val PICTURE = "com.harrbor.harrbor_app.PICTURE"
    private val CHOICES = listOf("save" to "Save to Immich", "upscale_reduce" to "Upscale")

    fun offer(context: Context) {
        // Older phones have no such row.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val manager = context.getSystemService(ShortcutManager::class.java) ?: return
        manager.dynamicShortcuts = CHOICES.map { (id, label) ->
            ShortcutInfo.Builder(context, id)
                .setShortLabel(label)
                .setIcon(Icon.createWithResource(context, R.drawable.launcher_night))
                .setCategories(setOf(PICTURE))
                .setLongLived(true)
                .setIntent(Intent(Intent.ACTION_MAIN).setClass(context, MainActivity::class.java))
                .apply {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        // Only for sharing, not in the icon's own menu.
                        setExcludedFromSurfaces(ShortcutInfo.SURFACE_LAUNCHER)
                    }
                }
                .build()
        }
    }

    fun used(context: Context, choice: String?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        if (CHOICES.none { it.first == choice }) return
        context.getSystemService(ShortcutManager::class.java)?.reportShortcutUsed(choice)
    }
}
