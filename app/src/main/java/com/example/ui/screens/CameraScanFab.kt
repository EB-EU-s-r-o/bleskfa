package com.example.ui.screens

import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PhotoCamera
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.FloatingActionButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

/**
 * Plávajúce tlačidlo fotoaparátu v pravom dolnom rohu.
 * Prvý klik ho rozbalí s textom, druhý klik zavolá [onCapture].
 */
@Composable
fun CameraScanFab(
    onCapture: () -> Unit,
    modifier: Modifier = Modifier,
    testTag: String = "fab_instant_camera_capture"
) {
    var expanded by rememberSaveable { mutableStateOf(false) }

    ExtendedFloatingActionButton(
        onClick = {
            if (expanded) {
                expanded = false
                onCapture()
            } else {
                expanded = true
            }
        },
        modifier = modifier
            .offset(x = 16.dp)
            .testTag(testTag),
        expanded = expanded,
        containerColor = MaterialTheme.colorScheme.primary,
        contentColor = MaterialTheme.colorScheme.onPrimary,
        shape = RoundedCornerShape(topStart = 28.dp, bottomStart = 28.dp, topEnd = 0.dp, bottomEnd = 0.dp),
        elevation = FloatingActionButtonDefaults.elevation(defaultElevation = 6.dp),
        icon = {
            Icon(
                imageVector = Icons.Default.PhotoCamera,
                contentDescription = "Odfotiť nový doklad"
            )
        },
        text = {
            Text(
                text = "Odfotiť nový doklad",
                style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Bold)
            )
        }
    )
}
