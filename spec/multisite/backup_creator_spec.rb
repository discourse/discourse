# frozen_string_literal: true

RSpec.describe BackupRestore::Creator, type: :multisite do
  let(:test_class) { Class.new(described_class) { public :download_upload_groups } }

  it "downloads concurrently with the originating database context and waits for completion" do
    creator = test_class.new(nil)
    creator.instance_variable_set(:@s3_store, stub(s3_helper: stub(object: nil)))
    GlobalSetting.stubs(:backup_s3_download_concurrency).returns(2)
    barrier = Concurrent::CyclicBarrier.new(2)
    observations = Queue.new
    database = "second"
    creator.instance_variable_set(:@current_db, database)
    creator.define_singleton_method(:process_upload_group) do |group|
      raise "Workers did not start" unless barrier.wait(5)
      observations << [group, Thread.current, RailsMultisite::ConnectionManagement.current_db]
    end

    # Workers opening a new site connection at once deadlock the test transaction setup.
    RailsMultisite::ConnectionManagement.with_connection(database) do
      Timeout.timeout(10) { creator.download_upload_groups([1, 2]) }
    end

    results = 2.times.map { observations.pop }
    expect(results.map(&:first).sort).to eq([1, 2])
    expect(results.map { |result| result[1] }.uniq.size).to eq(2)
    expect(results.map { |result| result[2] }.uniq).to eq([database])
    expect(results.all? { |result| !result[1].alive? }).to eq(true)
  end
end
