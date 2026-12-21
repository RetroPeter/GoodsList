package com.retropeter.goodslist

import android.content.Context
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import com.retropeter.goodslist.ui.GoodsListApp

class MainActivity : ComponentActivity() {

    private val look by lazy { Look(applicationContext) }

    private val vm: GoodsListViewModel by viewModels {
        GoodsListViewModelFactory(SettingsStore(applicationContext), FileOfflineStore.create(applicationContext))
    }

    // The language chosen in the app, not only the phone's.
    override fun attachBaseContext(newBase: Context) {
        super.attachBaseContext(Look(newBase).wrap(newBase))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Draw behind status/navigation bar; Scaffold hands out the insets.
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        // Only a fresh start: after a rotation the link was handled already,
        // and a start from "recents" replays the old intent.
        if (savedInstanceState == null &&
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0
        ) {
            handleLink(intent)
        }
        setContent {
            GoodsListApp(vm, look, onLanguage = { language ->
                look.setLanguage(language)
                recreate()
            })
        }
    }

    override fun onStart() {
        super.onStart()
        vm.onForeground()
    }

    override fun onStop() {
        // A rotation restarts the activity, not the app: keep polling.
        if (!isChangingConfigurations) vm.onBackground()
        super.onStop()
    }

    /** singleTop: a share link opened while the app runs lands here. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleLink(intent)
    }

    /** `goodslist://join?api=…#<code>` from a landing page. */
    private fun handleLink(intent: Intent) {
        if (intent.action != Intent.ACTION_VIEW) return
        intent.dataString?.let(vm::openLink)
    }
}
