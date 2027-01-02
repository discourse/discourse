# frozen_string_literal: true

def brotli_s3_path(path)
  return path.sub(%r{^assets/js/}, "assets/br/").sub(/\.br$/, "") if path.start_with?("assets/js/")

  ext = File.extname(path)
  "#{path[0..-ext.length]}br#{ext}"
end

def existing_assets
  @existing_assets ||= Set.new(helper.list("assets/").map(&:key))
end

def prefix_s3_path(path)
  path = File.join(helper.s3_bucket_folder_path, path) if helper.s3_bucket_folder_path
  path
end

def should_skip?(path)
  return false if ENV["FORCE_S3_UPLOADS"]
  existing_assets.include?(prefix_s3_path(path))
end

def upload(path, remote_path, content_type, content_encoding = nil, logger:)
  options = {
    cache_control: "max-age=31556952, public, immutable",
    content_type: content_type,
  }.merge(Discourse.store.default_s3_options(secure: false))

  options[:content_encoding] = content_encoding if content_encoding

  if should_skip?(remote_path)
    logger << "Skipping: #{remote_path}\n"
  else
    logger << "Uploading: #{remote_path}\n"

    File.open(path) { |file| helper.upload(file, remote_path, options) }
  end
end

def use_db_s3_config
  ENV["USE_DB_S3_CONFIG"]
end

def helper
  @helper ||= S3Helper.build_from_config(use_db_s3_config: use_db_s3_config)
end

def assets
  load_path = Rails.application.assets.load_path

  results = Set.new

  load_path.assets.each do |asset|
    fullpath = "#{Rails.root.join("public/assets/#{asset.digested_path}")}"

    next if fullpath.end_with?(".gz", ".br")

    content_type = MiniMime.lookup_by_filename(fullpath)&.content_type
    content_type ||= "application/json" if fullpath.end_with?(".map")

    next unless content_type

    asset_path = "assets/#{asset.digested_path}"
    results << [fullpath, asset_path, content_type]

    if File.exist?(fullpath + ".br")
      results << [fullpath + ".br", brotli_s3_path(asset_path), content_type, "br"]
    end
  end

  results.to_a
end

def asset_paths
  Set.new(assets.map { |_, asset_path| asset_path })
end

def stale_asset_grace_period
  7.days
end

def stale_assets_object
  helper.object("stale-assets.json")
end

def read_stale_assets
  JSON.parse(stale_assets_object.get.body.read)
rescue Aws::S3::Errors::NoSuchKey
  {}
end

# Holds only public asset paths and dates, so being readable on a public bucket is harmless.
def write_stale_assets(stale_since)
  stale_assets_object.put(
    body: stale_since.to_json,
    content_type: "application/json",
    **FileStore::S3Store.default_s3_options(secure: true),
  )
end

def ensure_s3_configured!
  unless GlobalSetting.use_s3? || use_db_s3_config
    STDERR.puts "ERROR: Ensure S3 is configured in site settings or DISCOURSE_S3_* environment vars"
    exit 1
  end
end

task "s3:ensure_cors_rules" => :environment do
  ensure_s3_configured!

  puts "Installing CORS rules..."
  result = S3CorsRulesets.sync(use_db_s3_config: use_db_s3_config)

  if !result
    puts "skipping"
    next
  end

  puts "Assets rules status: #{result[:assets_rules_status]}."
  puts "Backup rules status: #{result[:backup_rules_status]}."
  puts "Direct upload rules status: #{result[:direct_upload_rules_status]}."
end

task "s3:upload_assets" => [:environment, "s3:ensure_cors_rules"] do
  logger = Logger.new(STDOUT)

  # Initialize S3 client state before spawning threads
  existing_assets

  pool = Concurrent::FixedThreadPool.new(8)

  # Use promises so we can detect failures
  promises =
    assets.map { |asset| Concurrent::Promise.execute(executor: pool) { upload(*asset, logger:) } }

  pool.shutdown
  pool.wait_for_termination

  # Check for failures
  failed = promises.select(&:rejected?)
  if failed.any?
    logger.error "\n#{failed.size} asset upload(s) failed:"
    failed.each { |promise| logger.error "  #{promise.reason}" }
    raise "Asset upload failed. See errors above."
  end
end

task "s3:expire_missing_assets" => :environment do
  ensure_s3_configured!

  puts "Checking for stale S3 assets..."

  if Discourse.readonly_mode?
    puts "Discourse is in readonly mode. Skipping s3 asset deletion in case this is a read-only mirror of a live site."
    exit 0
  end

  stale_assets = existing_assets.dup

  # Check that all current assets are uploaded, and remove them from the stale list
  asset_paths.each do |current_asset_path|
    uploaded = stale_assets.delete?(prefix_s3_path(current_asset_path))
    if !uploaded
      puts "A current asset does not exist on S3 (#{current_asset_path}). Aborting cleanup task."
      exit 1
    end
  end

  now = Time.now.utc
  previous_stale_since = read_stale_assets
  stale_since = stale_assets.to_h { |key| [key, previous_stale_since[key] || now.iso8601] }

  assets_to_delete =
    stale_since.filter_map do |key, since|
      key if Time.iso8601(since) <= now - stale_asset_grace_period
    end

  assets_to_delete.each do |to_delete|
    if !to_delete.start_with?(prefix_s3_path("assets/"))
      # Sanity check, this should never happen
      raise "Attempted to delete a non-/asset S3 path (#{to_delete}). Aborting"
    end
  end

  write_stale_assets(stale_since.except(*assets_to_delete))

  puts "Found #{stale_since.size} stale assets, #{assets_to_delete.size} of them stale for more than #{stale_asset_grace_period.inspect}"

  assets_to_delete.each_slice(500) do |slice|
    message = "Deleting #{slice.size} assets...\n"
    message += slice.join("\n").indent(2)
    puts message
    helper.delete_objects(slice)
    puts "... done"
  end
end
