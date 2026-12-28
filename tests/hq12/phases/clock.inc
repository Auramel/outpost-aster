	// Diagnostic copy only. CPU and elapsed time are independent clocks.
	PackedInt64Array hq12_clock() const {
		PackedInt64Array stamps;
		stamps.resize(4);
		stamps.set(0, clock_gettime_nsec_np(CLOCK_UPTIME_RAW));
		stamps.set(1, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID));
		stamps.set(2, clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID));
		stamps.set(3, pthread_main_np());
		return stamps;
	}
