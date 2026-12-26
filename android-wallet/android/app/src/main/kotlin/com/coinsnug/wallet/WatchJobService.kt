package com.coinsnug.wallet

import android.app.job.JobParameters
import android.app.job.JobService
import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executors
import java.util.concurrent.Future

/** Manifest binding requires BIND_JOB_SERVICE. The OS chooses the schedule.
 * Neither a Flutter engine nor an unlocked session is started for the job. */
class WatchJobService : JobService() {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    @Volatile private var current: JobParameters? = null
    private var work: Future<*>? = null

    override fun onStartJob(params: JobParameters): Boolean {
        if (current != null) return false
        current = params
        work = worker.submit {
            try {
                WatchNotifications.background(applicationContext) { current === params }
            } catch (_: Exception) {
                // Keep the last durable checkpoint. The OS owns the next run.
            } catch (_: LinkageError) {
                // Missing platform services never authorize an address lookup.
            } finally {
                main.post {
                    if (current === params) {
                        current = null
                        work = null
                        jobFinished(params, false)
                    }
                }
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        if (current?.jobId == params.jobId) stopWork()
        return false
    }

    private fun stopWork() {
        current = null
        work?.cancel(true)
        work = null
    }

    override fun onDestroy() {
        stopWork()
        worker.shutdownNow()
        super.onDestroy()
    }
}
