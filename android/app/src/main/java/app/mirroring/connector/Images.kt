package app.mirroring.connector

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.util.Base64
import java.io.ByteArrayOutputStream

object Images {
    fun encode(source: Bitmap, maxSide: Int, format: Bitmap.CompressFormat): String {
        // Hardware bitmaps can't be drawn onto a software canvas.
        val readable = if (source.config == Bitmap.Config.HARDWARE) source.copy(Bitmap.Config.ARGB_8888, false) else source
        val scale = minOf(1f, maxSide.toFloat() / maxOf(readable.width, readable.height))
        val scaled = Bitmap.createScaledBitmap(
            readable, maxOf(1, (readable.width * scale).toInt()), maxOf(1, (readable.height * scale).toInt()), true,
        )
        val out = ByteArrayOutputStream()
        scaled.compress(format, 85, out)
        return Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
    }

    fun encode(drawable: Drawable, side: Int): String {
        val bitmap = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        drawable.setBounds(0, 0, side, side)
        drawable.draw(Canvas(bitmap))
        return encode(bitmap, side, Bitmap.CompressFormat.PNG)
    }
}
