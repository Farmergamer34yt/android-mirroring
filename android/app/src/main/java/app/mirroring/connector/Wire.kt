package app.mirroring.connector

import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.atomic.AtomicBoolean

/** Raised by a command to send its message back to the Mac. */
class CommandError(message: String) : Exception(message)

fun interface CommandHandler {
    fun handle(cmd: String, args: JSONObject): JSONObject
}

/**
 * One connected Mac. Messages are JSON, one per line, in both directions.
 *
 * Writing happens on its own thread behind a bounded queue, so a stalled Mac never blocks the notification
 * service. A Mac that falls too far behind is disconnected and syncs again when it reconnects.
 *
 * This file has no Android dependencies so that it can be tested on a plain JVM.
 */
class Peer(
    input: InputStream,
    private val output: OutputStream,
    private val transport: Closeable,
    private val handler: CommandHandler,
    private val executor: ExecutorService,
    private val onClosed: (Peer) -> Unit,
) {
    private val input = BufferedInputStream(input)
    private val outgoing = LinkedBlockingQueue<ByteArray>(MAX_QUEUED)
    private val closed = AtomicBoolean(false)

    fun start() {
        Thread({ readLoop() }, "connector-read").start()
        Thread({ writeLoop() }, "connector-write").start()
    }

    fun sendEvent(name: String, data: JSONObject) =
        send(JSONObject().put("event", name).put("data", data))

    fun close() {
        if (!closed.compareAndSet(false, true)) return
        outgoing.clear()
        outgoing.offer(STOP)
        try { transport.close() } catch (_: IOException) { }
        onClosed(this)
    }

    private fun send(message: JSONObject) {
        if (closed.get()) return
        // JSONObject escapes line breaks inside strings, so a message is always exactly one line.
        val line = (message.toString() + "\n").toByteArray(Charsets.UTF_8)
        if (!outgoing.offer(line)) close()
    }

    private fun writeLoop() {
        try {
            while (true) {
                val line = outgoing.take()
                if (line === STOP) return
                output.write(line)
                if (outgoing.isEmpty()) output.flush()
            }
        } catch (_: IOException) {
            close()
        } catch (_: InterruptedException) {
            close()
        }
    }

    private fun readLoop() {
        try {
            while (!closed.get()) {
                val line = readLine() ?: break
                if (line.isNotBlank()) dispatch(line)
            }
        } catch (_: IOException) {
            // The Mac went away.
        } finally {
            close()
        }
    }

    private fun readLine(): String? {
        val buffer = ByteArrayOutputStream()
        while (true) {
            val b = input.read()
            if (b < 0) return null
            if (b == '\n'.code) return buffer.toString("UTF-8")
            if (buffer.size() >= MAX_REQUEST) throw IOException("Request too long")
            buffer.write(b)
        }
    }

    private fun dispatch(line: String) {
        val request = try { JSONObject(line) } catch (_: Exception) { return }
        val id = request.optInt("id", -1)
        val cmd = request.optString("cmd")
        if (id < 0 || cmd.isEmpty()) return
        try {
            executor.execute {
                val reply = JSONObject().put("id", id)
                try {
                    reply.put("data", handler.handle(cmd, request)).put("ok", true)
                } catch (e: CommandError) {
                    reply.put("ok", false).put("error", e.message)
                } catch (e: SecurityException) {
                    reply.put("ok", false).put("error", "Permission needed on the phone")
                } catch (e: Exception) {
                    reply.put("ok", false).put("error", "${e.javaClass.simpleName}: ${e.message}")
                }
                send(reply)
            }
        } catch (_: java.util.concurrent.RejectedExecutionException) {
            close()
        }
    }

    private companion object {
        const val MAX_QUEUED = 2000
        const val MAX_REQUEST = 1 shl 20
        val STOP = ByteArray(0)
    }
}
