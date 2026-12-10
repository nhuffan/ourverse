package app.ourverse.shared.data.local

import android.content.Context
import app.cash.sqldelight.driver.android.AndroidSqliteDriver
import app.ourverse.shared.data.local.db.OurverseDb
import app.ourverse.shared.platform.DraftPhotoStore
import java.io.File

/** App-private database (excluded from backup by the app's backup rules). */
fun androidLocalDatabase(context: Context): LocalDatabase =
    LocalDatabase(AndroidSqliteDriver(OurverseDb.Schema, context.applicationContext, "ourverse-cache.db"))

/** Draft photos live in no-backup storage: they are private and only needed until published. */
class AndroidDraftPhotoStore(context: Context) : DraftPhotoStore {
    private val dir = File(context.noBackupFilesDir, "diary-drafts").apply { mkdirs() }
    override val directory: String = dir.absolutePath
    override fun read(fileName: String): ByteArray? = file(fileName)?.takeIf { it.exists() }?.readBytes()
    override fun delete(fileName: String) { file(fileName)?.delete() }
    override fun deleteAll() { dir.listFiles()?.forEach { it.delete() } }

    private fun file(name: String): File? = name.takeIf { it.isNotBlank() && '/' !in it && name != ".." }?.let { File(dir, it) }
}
