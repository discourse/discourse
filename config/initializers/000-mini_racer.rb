# frozen_string_literal: true

MiniRacer::Platform.set_flags!(:disallow_code_generation_from_strings)
MiniRacer::Platform.set_flags!(:single_threaded) if GlobalSetting.mini_racer_single_threaded
