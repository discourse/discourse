# frozen_string_literal: true

DiscourseEvent.on(:restore_complete) do
  ScreenedEmail.clear_cache!
  ScreenedIpAddress.clear_cache!
  WebHook.clear_active_web_hooks_cache!
  WordWatcher.clear_cache!
end
