@file:OptIn(ExperimentalMaterial3Api::class)

package com.retropeter.goodslist.ui

import androidx.activity.compose.BackHandler
import androidx.compose.ui.res.painterResource
import androidx.compose.material3.TextButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.retropeter.goodslist.R

/** Version, author, support, licence, source and privacy, centered as in Codex Culinarium. */
@Composable
internal fun AboutScreen(snackbar: SnackbarHostState, onBack: () -> Unit, onPrivacy: (() -> Unit)?) {
    BackHandler(onBack = onBack)
    val uriHandler = LocalUriHandler.current
    val open = { url: String -> runCatching { uriHandler.openUri(url) }; Unit }
    val context = LocalContext.current
    val version = remember {
        runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }
            .getOrNull().orEmpty()
    }
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    SettingsColumn(
        snackbar = snackbar,
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.about_title)) },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.action_back))
                    }
                },
            )
        },
    ) {
        Section {
            AppLogo(size = 88)
            Text(stringResource(R.string.brand_name), style = MaterialTheme.typography.headlineMedium)
            Text(stringResource(R.string.about_version, version), color = muted)
            Text("© 2026 Peter Schäfer (RetroPeter)")
            TextLink("www.RetroPeter.de") { open("https://www.retropeter.de") }
        }
        HorizontalDivider()
        Section {
            Text(stringResource(R.string.about_coffee), textAlign = TextAlign.Center)
            Button(
                onClick = { open("https://www.buymeacoffee.com/RetroPeter") },
                shape = MaterialTheme.shapes.medium,
                // The "Buy me a coffee" brand yellow, the same in all apps.
                colors = ButtonDefaults.buttonColors(
                    containerColor = Color(0xFFFFDD00),
                    contentColor = Color(0xFF0D0C22),
                ),
            ) {
                Icon(painterResource(R.drawable.ic_coffee), contentDescription = null, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(8.dp))
                Text("Buy me a coffee", fontWeight = FontWeight.SemiBold)
            }
        }
        HorizontalDivider()
        Section {
            Text(stringResource(R.string.about_licence), textAlign = TextAlign.Center)
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                TextLink(stringResource(R.string.about_source)) { open(REPO_URL) }
                TextLink(stringResource(R.string.about_report)) { open("$REPO_URL/issues") }
                TextLink(stringResource(R.string.about_licenses)) { open("$REPO_URL/blob/main/THIRD_PARTY_NOTICES.md") }
            }
        }
        HorizontalDivider()
        Section {
            Text(stringResource(R.string.action_privacy), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(stringResource(R.string.about_privacy_1), textAlign = TextAlign.Center)
            Text(stringResource(R.string.about_privacy_2), textAlign = TextAlign.Center)
            onPrivacy?.let { TextLink(stringResource(R.string.about_server_privacy), it) }
        }
    }
}

/** One centered block between the dividers. */
@Composable
private fun Section(content: @Composable ColumnScope.() -> Unit) {
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
        content = content,
    )
}

/** Short coral link, as in Codex Culinarium. */
@Composable
private fun TextLink(label: String, onClick: () -> Unit) {
    TextButton(onClick = onClick) {
        Text(label, color = LocalPalette.current.accentText, fontWeight = FontWeight.SemiBold)
    }
}

internal const val REPO_URL = "https://github.com/RetroPeter/GoodsList"
