package com.valhalla.valhalla

/** The native library finds these by the names of the package and the class. */
class ValhallaKotlin {
    external fun createActor(configPath: String, httpClient: Any?): Long
    external fun deleteActor(handle: Long)
    external fun route(handle: Long, request: ByteArray): ByteArray

    companion object {
        init {
            System.loadLibrary("valhalla-wrapper")
        }
    }
}
