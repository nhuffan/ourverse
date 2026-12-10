package app.ourverse.shared.data.local

import app.cash.sqldelight.driver.native.NativeSqliteDriver
import app.ourverse.shared.data.local.db.OurverseDb

/** Swift: `IosLocalKt.iosLocalDatabase()`. */
fun iosLocalDatabase(): LocalDatabase = LocalDatabase(NativeSqliteDriver(OurverseDb.Schema, "ourverse-cache.db"))
