package com.example.untitled

import android.content.ClipData
import android.content.Intent
import android.provider.MediaStore

/**
 * On phones without Android's photo picker (old, or without Google
 * services) the picker library asks for the system Files screen instead,
 * with Drive and Downloads. This asks for the phone's gallery app.
 */
object GalleryFallback {
    /**
     * The gallery version of [intent], or null when [intent] is not such a
     * request: a camera, or "Files", which takes any type of file.
     */
    fun galleryIntent(intent: Intent): Intent? {
        if (intent.action != Intent.ACTION_OPEN_DOCUMENT) return null
        val types = intent.getStringArrayExtra(Intent.EXTRA_MIME_TYPES)
            ?: arrayOf(intent.type ?: return null)
        if (types.isEmpty() || !types.all { it.startsWith("image/") || it.startsWith("video/") }) {
            return null
        }
        val videosOnly = types.all { it.startsWith("video/") }
        val store = if (videosOnly) {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }
        // Not "*/*" for photos with videos: contacts and music apps answer
        // that too. Galleries that support both read EXTRA_MIME_TYPES.
        return Intent(Intent.ACTION_PICK)
            .setDataAndType(store, if (videosOnly) "video/*" else "image/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, types)
            .putExtra(
                Intent.EXTRA_ALLOW_MULTIPLE,
                intent.getBooleanExtra(Intent.EXTRA_ALLOW_MULTIPLE, false)
            )
    }

    /**
     * The gallery's answer as the library reads it best: everything chosen
     * in the clip. Some galleries repeat the first photo as the data, and
     * the library then takes only that one.
     */
    fun allChosen(result: Intent): Intent {
        val single = result.data ?: return result
        return Intent(result).apply {
            if ((clipData?.itemCount ?: 0) == 0) clipData = ClipData.newRawUri(null, single)
            data = null
        }
    }
}
