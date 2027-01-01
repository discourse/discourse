# frozen_string_literal: true

RSpec.describe BackupRestore::Creator, type: :multisite do
  it "downloads concurrently with the originating database context and waits for completion" do
    GlobalSetting.stubs(:backup_s3_download_concurrency).returns(2)
    barrier = Concurrent::CyclicBarrier.new(2)
    observations = Queue.new
    database = "second"

    # Workers opening a new site connection at once deadlock the test transaction setup.
    RailsMultisite::ConnectionManagement.with_connection(database) do
      Dir.mktmpdir do |directory|
        setup_s3
        SiteSetting.include_s3_uploads_in_backups = true
        BackupRestore::LocalBackupStore.stubs(:base_directory).returns(directory)
        BackupRestore::BackupStore.stubs(:create).returns(
          stub(remote?: false, delete_old: nil, reset_cache: nil),
        )
        BackupRestore.stubs(:mark_as_not_running!)
        FileStore::S3Store.stubs(:new).returns(
          stub(s3_helper: stub(object: nil), upload_path: "uploads"),
        )
        creator = described_class.new(Discourse.system_user.id)
        creator.stubs(:mark_backup_as_running)
        creator.stubs(:listen_for_shutdown_signal)
        creator.stubs(:update_metadata)
        creator.stubs(:dump_public_schema)
        creator.stubs(:notify_user)
        creator.stubs(:group_remote_uploads_by_sha1).returns({ 1 => [1], 2 => [2] })
        dump = File.join(directory, BackupRestore::DUMP_FILE)
        File.write(dump, "dump")
        creator.instance_variable_set(:@tmp_directory, File.join(directory, "staging"))
        creator.instance_variable_set(:@dump_filename, dump)
        creator.instance_variable_set(:@local_uploads_directory, File.join(directory, "uploads"))
        creator.define_singleton_method(:process_upload_group) do |group|
          raise "Workers did not start" unless barrier.wait(5)
          observations << [
            group.first,
            Thread.current,
            RailsMultisite::ConnectionManagement.current_db,
          ]
        end

        Timeout.timeout(10) { creator.run }
        expect(creator.success).to eq(true)
      end
    end

    expect(observations.size).to eq(2)
    results = 2.times.map { observations.pop }
    expect(results.map(&:first).sort).to eq([1, 2])
    expect(results.map { |result| result[1] }.uniq.size).to eq(2)
    expect(results.map { |result| result[2] }.uniq).to eq([database])
    expect(results.all? { |result| !result[1].alive? }).to eq(true)
  end
end
