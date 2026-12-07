# Update theme field 164 (SCSS)
scss_content = File.read('/src/tmp/theme_164_clean.scss')
tf_scss = ThemeField.find(164)
tf_scss.value = scss_content
tf_scss.save!
puts "Updated ThemeField 164 (SCSS), length: #{tf_scss.value.length}"

# Update theme field 165 (Header JS)
js_content = File.read('/src/tmp/theme_header_clean.js')
tf_js = ThemeField.find(165)
tf_js.value = js_content
tf_js.value_baked = nil
tf_js.ensure_baked!
tf_js.save!
puts "Updated ThemeField 165 (Header JS), length: #{tf_js.value.length}"

# Sync baked JS to disk
jc = JavascriptCache.find_by(theme_field_id: 165)
if jc && jc.digest
  FileUtils.mkdir_p('/src/tmp/javascript-cache')
  File.write("/src/tmp/javascript-cache/#{jc.digest}.js", jc.content)
  puts "Saved /src/tmp/javascript-cache/#{jc.digest}.js (#{jc.content.length} bytes)"
end

# Clear stylesheet cache
Stylesheet::Manager.clear_theme_cache!
puts "Cleared theme stylesheet cache."

# Precompile all targets
manager = Stylesheet::Manager.new(theme_id: -1)
[:common, :common_theme, :desktop_theme, :mobile_theme, :color_definitions].each do |target|
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  details = manager.stylesheet_details(target)
  elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0).round(2)
  puts "Compiled #{target}: #{elapsed}s"
end

puts "SUCCESSFULLY APPLIED AND PRECOMPILED!"
