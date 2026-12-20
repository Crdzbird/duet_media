package ni.devotion.duet_media

import android.Manifest.permission.CAMERA
import android.Manifest.permission.RECORD_AUDIO
import android.app.Activity
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import org.mockito.ArgumentMatchers.any
import org.mockito.ArgumentMatchers.anyInt
import org.mockito.ArgumentMatchers.anyString
import org.mockito.ArgumentMatchers.eq
import org.mockito.Mockito.mock
import org.mockito.Mockito.never
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class PermissionPromptTest {
    private val granted = mutableSetOf<String>()
    private val answers = mutableListOf<Boolean>()
    private val prompt = PermissionPrompt()
    private val activity = activityDeclaring(CAMERA, RECORD_AUDIO)

    private fun activityDeclaring(vararg permissions: String): Activity {
        val info = PackageInfo().apply { requestedPermissions = arrayOf(*permissions) }
        val packages = mock(PackageManager::class.java)
        `when`(packages.getPackageInfo(anyString(), anyInt())).thenReturn(info)
        val activity = mock(Activity::class.java)
        `when`(activity.packageName).thenReturn("app")
        `when`(activity.packageManager).thenReturn(packages)
        `when`(activity.checkSelfPermission(anyString())).thenAnswer {
            if (it.getArgument<String>(0) in granted) {
                PackageManager.PERMISSION_GRANTED
            } else {
                PackageManager.PERMISSION_DENIED
            }
        }
        return activity
    }

    private fun verifyAsked(activity: Activity, vararg permissions: String) =
        verify(activity).requestPermissions(
            eq(arrayOf(*permissions)), eq(PermissionPrompt.REQUEST_CODE),
        )

    private fun answerDialog() = prompt.onRequestPermissionsResult(
        PermissionPrompt.REQUEST_CODE, emptyArray(), IntArray(0),
    )

    @Test
    fun theCameraQuestionIncludesTheMicrophone() {
        prompt.activity = activity
        prompt.ensureCamera(activity, withMicrophone = true, answers::add)
        verifyAsked(activity, CAMERA, RECORD_AUDIO)
        assertTrue(answers.isEmpty())

        granted.add(CAMERA)
        assertTrue(answerDialog())
        assertEquals(listOf(true), answers)
    }

    @Test
    fun anAppWithoutSoundAsksForTheCameraOnly() {
        prompt.activity = activity
        prompt.ensureCamera(activity, withMicrophone = false, answers::add)
        verifyAsked(activity, CAMERA)
    }

    @Test
    fun aRefusalIsPassedOn() {
        prompt.activity = activity
        prompt.ensureCamera(activity, withMicrophone = true, answers::add)
        answerDialog()
        assertEquals(listOf(false), answers)
    }

    @Test
    fun nothingIsAskedWhenTheCameraIsAllowed() {
        granted.add(CAMERA)
        prompt.activity = activity
        prompt.ensureCamera(activity, withMicrophone = true, answers::add)
        verify(activity, never()).requestPermissions(any(), anyInt())
        assertEquals(listOf(true), answers)
    }

    @Test
    fun theMicrophoneIsAskedForAlone() {
        granted.add(CAMERA)
        prompt.activity = activity
        prompt.ensureMicrophone(activity, answers::add)
        verifyAsked(activity, RECORD_AUDIO)
    }

    @Test
    fun aPermissionTheAppRemovedIsNotAskedFor() {
        val silent = activityDeclaring(CAMERA)
        prompt.activity = silent
        prompt.ensureCamera(silent, withMicrophone = true, answers::add)
        verifyAsked(silent, CAMERA)
    }

    @Test
    fun twoCallsShareOneQuestion() {
        prompt.activity = activity
        prompt.ensureCamera(activity, withMicrophone = true, answers::add)
        prompt.ensureCamera(activity, withMicrophone = true, answers::add)
        verifyAsked(activity, CAMERA, RECORD_AUDIO)
        answerDialog()
        assertEquals(listOf(false, false), answers)
    }

    @Test
    fun withoutAnActivityTheAnswerIsWhatIsKnown() {
        prompt.ensureCamera(activity, withMicrophone = true, answers::add)
        assertEquals(listOf(false), answers)
    }

    @Test
    fun leavingTheScreenAnswersWhoeverWaits() {
        prompt.activity = activity
        prompt.ensureCamera(activity, withMicrophone = true, answers::add)
        prompt.giveUp(activity)
        assertEquals(listOf(false), answers)
    }

    @Test
    fun theAnswerToAnotherQuestionIsIgnored() =
        assertFalse(prompt.onRequestPermissionsResult(1, emptyArray(), IntArray(0)))
}
