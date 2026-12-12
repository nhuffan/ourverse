package app.ourverse.android

import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.test.platform.app.InstrumentationRegistry
import app.ourverse.android.ui.OurverseApp
import app.ourverse.android.ui.OurverseTheme
import app.ourverse.shared.data.remote.SupabaseConfig
import app.ourverse.shared.platform.InMemorySecureStore
import app.ourverse.shared.presentation.AppController
import org.junit.Before
import org.junit.Rule
import org.junit.Test

/**
 * Signed-out smoke tests. The controller uses an in-memory session and an unreachable placeholder
 * backend, so no network or account is needed; validation errors come from the shared controller.
 */
class SignInScreenTest {
    @get:Rule val compose = createComposeRule()
    private val res = InstrumentationRegistry.getInstrumentation().targetContext.resources

    @Before
    fun setUp() {
        val controller = AppController.create(
            SupabaseConfig("https://ui-test.invalid", "ui-test"),
            InMemorySecureStore(),
            deviceLocale = "en",
        )
        compose.setContent { OurverseTheme { OurverseApp(controller) } }
        compose.waitUntil(10_000) {
            compose.onAllNodesWithTagExists("auth.email")
        }
    }

    @Test
    fun submitStaysDisabledUntilBothFieldsAreFilled() {
        compose.onNodeWithTag("auth.submit").assertIsNotEnabled()
        compose.onNodeWithTag("auth.email").performTextInput("someone@example.com")
        compose.onNodeWithTag("auth.submit").assertIsNotEnabled()
        compose.onNodeWithTag("auth.password").performTextInput("password123")
        compose.onNodeWithTag("auth.submit").assertIsEnabled()
    }

    @Test
    fun invalidEmailIsRejectedLocally() {
        compose.onNodeWithTag("auth.email").performTextInput("not-an-email")
        compose.onNodeWithTag("auth.password").performTextInput("password123")
        compose.onNodeWithTag("auth.submit").performClick()
        compose.onNodeWithText(res.getString(R.string.err_email)).assertExists()
    }

    @Test
    fun createAccountRequiresEightCharacters() {
        compose.onNodeWithText(res.getString(R.string.create_account)).performClick()
        compose.onNodeWithTag("auth.email").performTextInput("someone@example.com")
        compose.onNodeWithTag("auth.password").performTextInput("short")
        compose.onNodeWithTag("auth.submit").performClick()
        compose.onNodeWithText(res.getString(R.string.err_password_short)).assertExists()
    }

    private fun androidx.compose.ui.test.junit4.ComposeContentTestRule.onAllNodesWithTagExists(tag: String) =
        onAllNodes(androidx.compose.ui.test.hasTestTag(tag)).fetchSemanticsNodes().isNotEmpty()
}
