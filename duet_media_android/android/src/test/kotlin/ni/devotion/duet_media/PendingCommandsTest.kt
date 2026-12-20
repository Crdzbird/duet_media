package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

internal class PendingCommandsTest {
    private val ran = mutableListOf<String>()
    private val errors = mutableListOf<String>()
    private var isArmed = false
    private val commands = PendingCommands(
        arm = { isArmed = true },
        disarm = { isArmed = false },
        onError = errors::add,
    )

    @Test
    fun runsAtOnceWhenTheCameraIsReady() {
        commands.whenSettled { ran += "photo" }
        commands.whenOpen { ran += "record" }
        assertEquals(listOf("photo", "record"), ran)
    }

    @Test
    fun keepsTheOrderUntilTheCameraIsOpen() {
        commands.opening()
        commands.whenOpen { ran += "record" }
        commands.whenSettled { ran += "photo" }
        commands.whenOpen { ran += "stop" }
        assertTrue(ran.isEmpty())
        commands.settled()
        assertEquals(listOf("record", "photo", "stop"), ran)
    }

    @Test
    fun onlyAPhotoWaitsForANewSessionOfAnOpenCamera() {
        commands.settling()
        commands.whenSettled { ran += "photo" }
        commands.whenOpen { ran += "record" }
        assertEquals(listOf("record"), ran)
        commands.settled()
        assertEquals(listOf("record", "photo"), ran)
    }

    @Test
    fun aPhotoWaitsAgainWhenARecordingMakesANewSession() {
        commands.opening()
        commands.whenOpen { commands.settling() }
        commands.whenSettled { ran += "photo" }
        commands.whenOpen { ran += "stop" }
        commands.settled()
        assertEquals(listOf("stop"), ran)
        commands.settled()
        assertEquals(listOf("stop", "photo"), ran)
    }

    @Test
    fun theTimerRunsOnlyWhileTheCameraSettles() {
        commands.opening()
        assertTrue(isArmed)
        commands.settled()
        assertFalse(isArmed)
    }

    @Test
    fun anErrorDoesNotStopTheNextCommand() {
        commands.opening()
        commands.whenOpen { error("broken") }
        commands.whenOpen { ran += "next" }
        commands.settled()
        assertEquals(listOf("next"), ran)
        assertEquals(listOf("broken"), errors)
    }

    @Test
    fun aRecordingGoesOnWhenTheLastOneEndedAndAPhotoWaits() {
        commands.opening()
        commands.whenSettled { ran += "photo" }
        commands.whenOpen { ran += "recording" }
        commands.opened()
        assertEquals(listOf("recording"), ran)
        commands.whenOpen { ran += "stop" }
        commands.settled()
        assertEquals(listOf("recording", "stop", "photo"), ran)
    }
}
