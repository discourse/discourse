#!/usr/bin/env ruby
# frozen_string_literal: true
# rubocop:disable Discourse/NoChdir

require "bundler/setup"
require "fileutils"
require "tempfile"
require "open3"
require "json"
require "time"
require "parallel"

require_relative "../lib/version"

DOWNLOAD_PRE_BUILT_ASSETS = ENV["DISCOURSE_DOWNLOAD_PRE_BUILT_ASSETS"] != "0"
DOWNLOAD_TEMP_FILE = "#{__dir__}/../tmp/assets.tar.gz"
DOWNLOAD_EXTRACT_DIR = "#{__dir__}/../tmp/extracted_assets"

PRE_BUILD_ROOT = "https://get.discourse.org/discourse-assets"
LATEST_PRE_BUILD_ROOT = "https://github.com/discourse/discourse-assets/releases/latest/download"

JS_SOURCE_PATHS = %w[frontend package.json pnpm-lock.yaml]

EMBER_APP_DIR = "frontend/discourse"
BUILD_INFO_FILE = "#{EMBER_APP_DIR}/dist/BUILD_INFO.json"

Dir.chdir("#{__dir__}/..")

def capture(*args)
  output, status = Open3.capture2(*args)
  raise "Command failed: #{args.inspect}" if status != 0
  output
end

def log(message)
  STDERR.puts "[assemble_ember_build] #{message}"
end

# Returns a git tree-hash representing the current state of Discourse core JS source paths.
# Only files in JS_SOURCE_PATHS are included in the tree hash.
def core_tree_hash
  Tempfile.create do |f|
    f.close

    git_dir = capture("git", "rev-parse", "--git-dir").strip
    FileUtils.cp "#{git_dir}/index", f.path

    env = { "GIT_INDEX_FILE" => f.path }

    # Remove all files from the index, then add only JS_SOURCE_PATHS
    system(env, "git", "rm", "-r", "--cached", ".", "--quiet", exception: true)
    system(env, "git", "add", *JS_SOURCE_PATHS, exception: true)

    capture(env, "git", "write-tree").strip
  end
end

def resolved_ember_env
  ENV["EMBER_ENV"] || "development"
end

def ci_minify?
  ENV["DISCOURSE_CI_MINIFY"] == "1"
end

def load_plugins?
  ENV["LOAD_PLUGINS"] != "0"
end

def build_info
  info = { "ember_env" => resolved_ember_env, "core_tree_hash" => core_tree_hash }
  info["ci_minify"] = true if ci_minify?
  info
end

def existing_core_build_usable?(build_info_file = BUILD_INFO_FILE)
  if !File.exist?(build_info_file)
    log "No existing build info file found."
    return false
  end

  existing = JSON.parse(File.read(build_info_file))
  expected = build_info

  if existing == expected
    true
  else
    log <<~MSG
      Existing build is not reusable.
      - Existing: #{existing.inspect}
      - Current: #{expected.inspect}
    MSG
    false
  end
end

def download_archive(url)
  puts "Fetching and extracting #{url}..."
  http_code, status =
    Open3.capture2("curl", "-sS", "-L", "-w", "%{http_code}", "-o", DOWNLOAD_TEMP_FILE, url)
  http_code = http_code.strip

  if status.success? && http_code == "200"
    :ok
  elsif status.success? && http_code == "404"
    log "Prebuilt assets not found at #{url} (HTTP 404)"
    :not_found
  else
    log "Failed to download #{url} (HTTP #{http_code}, exit status #{status&.exitstatus})"
    :error
  end
end

def install_prebuilt_plugins(source_dir, dest_dir)
  return if !Dir.exist?(source_dir)

  plugin_dirs = Dir.children(source_dir)
  plugin_dirs.each do |plugin_dir|
    plugin_source = File.join(source_dir, plugin_dir)
    next if !File.directory?(plugin_source)

    plugin_dest = File.join(dest_dir, plugin_dir)
    files = Dir.glob("{js/**/*,map/**/*,manifest.json}", base: plugin_source)

    files.each do |relative_path|
      src_path = File.join(plugin_source, relative_path)
      next if !File.file?(src_path) || File.symlink?(src_path)

      dest_path = File.join(plugin_dest, relative_path)
      FileUtils.mkdir_p(File.dirname(dest_path))
      tmp_path = "#{dest_path}.tmp.#{Process.pid}"
      FileUtils.cp(src_path, tmp_path)
      File.rename(tmp_path, dest_path)
    end
  end
end

def download_prebuild_assets!(include_core: true, include_plugins: true)
  return false if !DOWNLOAD_PRE_BUILT_ASSETS
  return false if !include_core && !include_plugins

  if include_core
    status_output = capture("git", "status", "--porcelain", *JS_SOURCE_PATHS).strip
    git_is_clean = status_output.empty?
    if !git_is_clean
      log "JS-related files in the git working directory have been changed. Skipping download of prebuilt assets."
      return false
    end
  end

  core_commit_hash = capture("git", "rev-parse", "HEAD").strip
  version_string = "#{Discourse::VERSION::STRING}-#{core_commit_hash.slice(0, 8)}"

  FileUtils.mkdir_p(File.dirname(DOWNLOAD_TEMP_FILE))

  exact_url = "#{PRE_BUILD_ROOT}/#{version_string}/#{resolved_ember_env}.tar.gz"
  download_result = download_archive(exact_url)

  if download_result == :not_found && Discourse::VERSION::STRING.end_with?("-latest")
    latest_url = "#{LATEST_PRE_BUILD_ROOT}/#{resolved_ember_env}.tar.gz"
    download_result = download_archive(latest_url)
  end

  return false if download_result != :ok

  extract_dirs = []
  extract_dirs << "core" if include_core
  extract_dirs << "plugins" if include_plugins

  FileUtils.rm_rf(DOWNLOAD_EXTRACT_DIR)
  FileUtils.mkdir_p(DOWNLOAD_EXTRACT_DIR)
  begin
    system(
      "tar",
      "-xzf",
      DOWNLOAD_TEMP_FILE,
      "-C",
      DOWNLOAD_EXTRACT_DIR,
      *extract_dirs,
      exception: true,
    )
  rescue RuntimeError => e
    log "Failed to extract prebuilt assets: #{e.message}"
    return false
  end

  core_installed = false
  if include_core && existing_core_build_usable?("#{DOWNLOAD_EXTRACT_DIR}/core/BUILD_INFO.json")
    FileUtils.rm_rf("#{EMBER_APP_DIR}/dist")
    FileUtils.mv("#{DOWNLOAD_EXTRACT_DIR}/core", "#{EMBER_APP_DIR}/dist")
    core_installed = true
  end

  if include_plugins
    install_prebuilt_plugins("#{DOWNLOAD_EXTRACT_DIR}/plugins", "app/assets/generated")
  end

  puts "Prebuilt assets downloaded and extracted successfully." if core_installed || include_plugins
  include_core ? core_installed : true
ensure
  FileUtils.rm_f(DOWNLOAD_TEMP_FILE) if File.exist?(DOWNLOAD_TEMP_FILE)
  FileUtils.rm_rf(DOWNLOAD_EXTRACT_DIR) if File.exist?(DOWNLOAD_EXTRACT_DIR)
end

build_cmd = %w[pnpm build]
build_env = { "CI" => "1", "SKIP_DB_AND_REDIS" => "1" }

core_build_reusable = existing_core_build_usable?

if !core_build_reusable
  if !ci_minify?
    core_build_reusable =
      download_prebuild_assets!(include_core: true, include_plugins: load_plugins?)
  elsif load_plugins?
    download_prebuild_assets!(include_core: false, include_plugins: true)
  end
end

if core_build_reusable
  log "Reusing existing core ember build. All done."
else
  log "Running full core build..."
  system(build_env, *build_cmd, exception: true, chdir: EMBER_APP_DIR)
  File.write(BUILD_INFO_FILE, JSON.pretty_generate(build_info))
end

if load_plugins?
  build_plugin_env = { "SKIP_DB_AND_REDIS" => "1" }

  # Plugin JS usually comes from a prebuilt bundle. When there's no bundle, e.g.
  # in a theme's CI running against a custom core ref, we build it here instead.
  build_plugin_env["LOAD_PLUGINS"] = ENV.fetch("LOAD_PLUGINS", "1")

  system(build_plugin_env, "bin/rake", "assets:precompile:build_plugins", exception: true)
end

if ARGV.include?("--compress")
  files = [
    *Dir.glob("#{EMBER_APP_DIR}/dist/**/*.{js,wasm}"),
    *Dir.glob("app/assets/generated/**/*.{js,wasm}"),
  ]
  Parallel.map(files, in_threads: 4) do |file|
    next if File.exist?("#{file}.br")

    start = Time.now
    system("brotli", "-f", "--quality=11", "-o", "#{file}.br.tmp", file, exception: true)
    File.rename("#{file}.br.tmp", "#{file}.br")
    puts "Compressed #{file} in #{(Time.now - start).round(2)}s"
  end
end
