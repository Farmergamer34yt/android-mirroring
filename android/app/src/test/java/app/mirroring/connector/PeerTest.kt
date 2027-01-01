package app.mirroring.connector

import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class PeerTest {
    private val pool = Executors.newFixedThreadPool(2)
    private val closed = CountDownLatch(1)
    private lateinit var mac: Socket
    private lateinit var peer: Peer

    @Before fun connect() {
        ServerSocket(0, 1, InetAddress.getLoopbackAddress()).use { server ->
            mac = Socket(server.inetAddress, server.localPort)
            val phone = server.accept()
            peer = Peer(phone.getInputStream(), phone.getOutputStream(), phone, { cmd, args ->
                when (cmd) {
                    "echo" -> JSONObject().put("text", args.getString("text"))
                    "denied" -> throw SecurityException("secret detail")
                    else -> throw CommandError("Unknown command: $cmd")
                }
            }, pool) { closed.countDown() }
            peer.start()
        }
        mac.soTimeout = 5000
    }

    @After fun disconnect() {
        mac.close()
        pool.shutdownNow()
    }

    private val lines by lazy { mac.getInputStream().bufferedReader() }
    private fun send(line: String) = mac.getOutputStream().write((line + "\n").toByteArray())
    private fun reply() = JSONObject(lines.readLine())

    @Test fun repliesOnOneLineWithTheSameId() {
        val text = "two\nlines, \"quotes\" and 👩‍👧"
        send(JSONObject().put("id", 7).put("cmd", "echo").put("text", text).toString())
        val r = reply()
        assertEquals(7, r.getInt("id"))
        assertTrue(r.getBoolean("ok"))
        assertEquals(text, r.getJSONObject("data").getString("text"))
    }

    @Test fun reportsErrorsWithoutClosing() {
        send("""{"id":1,"cmd":"denied"}""")
        val r = reply()
        assertFalse(r.getBoolean("ok"))
        assertEquals("Permission needed on the phone", r.getString("error"))
        send("not json at all")
        send("""{"id":2,"cmd":"nope"}""")
        assertEquals("Unknown command: nope", reply().getString("error"))
    }

    @Test fun sendsEventsAndNoticesDisconnection() {
        peer.sendEvent("battery", JSONObject().put("percent", 80))
        assertEquals("battery", reply().getString("event"))
        mac.shutdownOutput()
        assertTrue(closed.await(5, TimeUnit.SECONDS))
        assertNull(lines.readLine())
    }

    @Test fun refusesAnEndlessLine() {
        val chunk = ByteArray(1 shl 16) { 'x'.code.toByte() }
        try { repeat(32) { mac.getOutputStream().write(chunk) } } catch (_: java.io.IOException) { }
        assertTrue(closed.await(5, TimeUnit.SECONDS))
    }
}
