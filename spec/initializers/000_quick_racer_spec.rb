# frozen_string_literal: true

RSpec.describe "QuickRacer initializer" do
  it "gives each uid its own cache directory directly under tmp" do
    Dir.mktmpdir do |root|
      Rails.stubs(:root).returns(Pathname.new(root))
      tmp = Pathname.new(root).join("tmp")
      dirs = []
      QuickRacer
        .expects(:ensure_precompiled!)
        .twice
        .with do |dir|
          expect(tmp).to be_directory
          dirs << dir
        end

      [0, 1000].each do |uid|
        Process.stubs(:euid).returns(uid)
        load File.expand_path("../../config/initializers/000-quick_racer.rb", __dir__)
      end

      expect(dirs).to eq([tmp.join("quick_racer_0"), tmp.join("quick_racer_1000")])
    end
  end

  it "stops boot when the guest can't be prepared" do
    QuickRacer.stubs(:ensure_precompiled!).raises(QuickRacer::Error, "no guest")

    expect {
      load File.expand_path("../../config/initializers/000-quick_racer.rb", __dir__)
    }.to raise_error(QuickRacer::Error, "no guest")
  end
end
