package com.example.untitled

import android.content.Intent
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService

/**
 * While the app is closed or in the background, Android draws the server's
 * push by itself, and gives every one a notification of its own. This names
 * a chat push after its conversation first, so a new one replaces the last
 * one of the same chat instead of being added under it.
 */
class NexusMessagingService : FlutterFirebaseMessagingService() {
    override fun handleIntent(intent: Intent) {
        chatTag(intent.getStringExtra("type"), intent.getStringExtra("conversation_id"))
            ?.let { intent.putExtra(TAG_KEY, it) }
        super.handleIntent(intent)
    }

    companion object {
        /** Where the FCM library looks for a push's notification tag. */
        private const val TAG_KEY = "gcm.n.tag"

        /** The same tag as `NotificationService.conversationTag` in Dart. */
        fun chatTag(type: String?, conversationId: String?): String? {
            val id = conversationId?.trim().orEmpty()
            return if (type == "chat.message" && id.isNotEmpty()) "chat:$id" else null
        }
    }
}
