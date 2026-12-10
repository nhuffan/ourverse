package app.ourverse.shared.data.local

import app.cash.sqldelight.db.SqlDriver
import app.ourverse.shared.data.local.db.OurverseDb

/** Platform-created SQLite database (see androidMain / iosMain factories). */
class LocalDatabase(driver: SqlDriver) {
    internal val db: OurverseDb = OurverseDb(driver)
}
