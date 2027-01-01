package app.mirroring.connector

import android.net.LocalServerSocket
import android.net.LocalSocket
import android.os.Process
import android.system.Os
import android.system.OsConstants
import android.util.Log
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors

/**
 * Listens on a local socket that the Mac reaches with `adb forward`.
 *
 * Any app on the phone can connect to an abstract local socket, so each caller's identity is checked: only the
 * adb daemon (the shell user, or root on some builds) is accepted. The user has already authorised that Mac.
 */
class ConnectorServer(
    private val handler: CommandHandler,
    private val onPeersChanged: (Int) -> Unit,
) {
    private val executor = Executors.newFixedThreadPool(4)
    private val peers = CopyOnWriteArrayList<Peer>()
    @Volatile private var socket: LocalServerSocket? = null
    @Volatile private var stopped = false

    val connectedCount: Int get() = peers.size

    fun start() {
        Thread({ acceptLoop() }, "connector-accept").start()
    }

    fun broadcast(event: String, data: JSONObject) {
        for (peer in peers) peer.sendEvent(event, data)
    }

    fun stop() {
        stopped = true
        socket?.let {
            // Closing alone doesn't wake a thread blocked in accept().
            try { Os.shutdown(it.fileDescriptor, OsConstants.SHUT_RDWR) } catch (_: Exception) { }
            try { it.close() } catch (_: IOException) { }
        }
        peers.forEach { it.close() }
        executor.shutdown()
    }

    private fun acceptLoop() {
        val server = bind() ?: return
        while (!stopped) {
            val client = try {
                server.accept()
            } catch (e: IOException) {
                if (stopped) return
                Thread.sleep(200)
                continue
            }
            if (!isAdb(client)) {
                client.close()
                continue
            }
            if (peers.size >= MAX_PEERS) peers.firstOrNull()?.close()
            val peer = Peer(client.inputStream, client.outputStream, Transport(client), handler, executor) {
                peers.remove(it)
                onPeersChanged(peers.size)
            }
            peers.add(peer)
            peer.start()
            onPeersChanged(peers.size)
        }
    }

    /** The previous instance may still hold the name for a moment when the service restarts. */
    private fun bind(): LocalServerSocket? {
        repeat(20) {
            if (stopped) return null
            try {
                return LocalServerSocket(SOCKET_NAME).also { socket = it }
            } catch (e: IOException) {
                Thread.sleep(250)
            }
        }
        Log.e("Connector", "Couldn't open the connector socket")
        return null
    }

    private fun isAdb(client: LocalSocket): Boolean = try {
        client.peerCredentials.uid.let { it == Process.SHELL_UID || it == Process.ROOT_UID }
    } catch (_: IOException) {
        false
    }

    private class Transport(private val socket: LocalSocket) : java.io.Closeable {
        override fun close() {
            try { socket.shutdownInput() } catch (_: IOException) { }
            try { socket.shutdownOutput() } catch (_: IOException) { }
            socket.close()
        }
    }

    companion object {
        const val SOCKET_NAME = "mirroring-connector"
        private const val MAX_PEERS = 2
    }
}
