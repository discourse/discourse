# frozen_string_literal: true

flags = %w[
  --enable-experimental-regexp-engine-on-excessive-backtracks
  --regexp-backtracks-before-fallback=50000
]
flags << :single_threaded if GlobalSetting.mini_racer_single_threaded

MiniRacer::Platform.set_flags!(*flags)
