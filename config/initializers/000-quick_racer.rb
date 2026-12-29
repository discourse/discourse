# frozen_string_literal: true

# Each uid gets its own cache because QuickRacer refuses a directory another uid owns.
cache_dir = Rails.root.join("tmp/quick_racer_#{Process.euid}")
FileUtils.mkdir_p(cache_dir.dirname)
QuickRacer.ensure_precompiled!(cache_dir)
