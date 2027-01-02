# frozen_string_literal: true

RSpec.describe JsonApiKit::Edition do
  subject(:edition) { described_class.for(version) }

  let(:version) { JsonApiKit::Timeline::FIRST_RELEASE }
  let(:title) { JsonApiKit::Name::Field.new(value: "title", type: "topics") }
  let(:member_name) { edition.glossary.member_name(title).value }
  let(:ordering) { edition.default_sorts.for(resource_class) }
  let(:version_change) do
    Class
      .new(JsonApiKit::VersionChange) do
        resource :topics do
          renamed_attribute from: :heading, to: :title
          changed_default_sort from: { created_at: :desc }
          removed_sort :legacy_rank
          removed_filter(:legacy_flag) { it }
        end
      end
      .new(__FILE__)
  end
  let(:changes) { [version_change] }
  let(:resource_class) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      filter(:visible) { it }
      sort :created_at
      sort :title
      default_sort title: :asc
    end
  end

  before do
    allow(JsonApiKit::VersionChanges.core).to receive(:after).with(version).and_return(changes, [])
  end

  describe ".for" do
    it "selects one change set for names and defaults" do
      expect([member_name, ordering]).to eq(["heading", { "created_at" => :desc }])
    end

    it "selects the pin's changes once" do
      edition.glossary
      edition.default_sorts
      expect(JsonApiKit::VersionChanges.core).to have_received(:after).with(version).once
    end

    context "when the registry's array changes after construction" do
      before do
        edition
        changes.clear
      end

      it "retains the edition's selected changes" do
        expect([member_name, ordering]).to eq(["heading", { "created_at" => :desc }])
      end
    end
  end

  describe ".current" do
    subject(:edition) { described_class.current }

    it "uses current names and defaults" do
      expect([member_name, ordering]).to eq(["title", { "title" => :asc }])
    end
  end

  describe "#glossary" do
    before { allow(JsonApiKit::Glossary).to receive(:new).and_call_original }

    it "builds the glossary with casing and version rules" do
      edition.glossary
      expect(JsonApiKit::Glossary).to have_received(:new).with(
        [JsonApiKit::Glossary::CasingRule, an_instance_of(JsonApiKit::Glossary::VersionRule)],
      )
    end

    it "retains the glossary for the edition" do
      expect(edition.glossary).to equal(edition.glossary)
    end
  end

  describe "#default_sorts" do
    it "retains the resolver for the edition" do
      expect(edition.default_sorts).to equal(edition.default_sorts)
    end
  end

  describe "#sorts_for" do
    subject(:sort_names) { edition.sorts_for(resource_class).names }

    let(:retained_sort) do
      edition
        .glossary
        .declared_name(JsonApiKit::Name::Sort.new(value: "legacyRank", type: "topics"))
        .value
    end

    it "combines current sorts with sorts removed after the edition" do
      expect(sort_names).to contain_exactly("created_at", "title", retained_sort)
    end
  end

  describe "#filters_for" do
    subject(:filter_names) { edition.filters_for(resource_class).names }

    let(:retained_filter) do
      edition
        .glossary
        .declared_name(JsonApiKit::Name::Filter.new(value: "legacyFlag", type: "topics"))
        .value
    end

    it "combines current filters with filters removed after the edition" do
      expect(filter_names).to contain_exactly("visible", retained_filter)
    end
  end

  describe "#converts?" do
    subject(:result) { edition.converts?(field_name) }

    let(:edition) { described_class.new(changes) }
    let(:field_name) { JsonApiKit::Name::Field.new(value: field, type: "topics") }
    let(:changes) do
      [
        Class
          .new(JsonApiKit::VersionChange) do
            resource :discussions do
              renamed_attribute from: :label,
                                to: :chained,
                                up: :upcase.to_proc,
                                down: :downcase.to_proc
            end
          end
          .new(__FILE__),
        Class
          .new(JsonApiKit::VersionChange) do
            renamed_type from: :discussions, to: :topics
            resource :topics do
              renamed_attribute from: :heading, to: :plain
              renamed_attribute from: :chained, to: :chained_title
              renamed_attribute from: :old_title,
                                to: :converted,
                                up: :upcase.to_proc,
                                down: :downcase.to_proc
              merged_attributes from: %i[prefix suffix],
                                to: :merged,
                                up: ->(a, b) { "#{a} #{b}" },
                                down: ->(v) { v.split(" ", 2) }
              split_attribute from: :full_body,
                              to: %i[intro split_body],
                              up: ->(v) { v.split(" ", 2) },
                              down: ->(a, b) { "#{a} #{b}" }
            end
          end
          .new(__FILE__),
      ]
    end

    context "when no change affects the attribute" do
      let(:field) { "views" }

      it { is_expected.to be(false) }
    end

    context "when renamed without a converter" do
      let(:field) { "plain" }

      it { is_expected.to be(false) }
    end

    context "when renamed with a converter" do
      let(:field) { "converted" }

      it { is_expected.to be(true) }
    end

    context "when merged" do
      let(:field) { "merged" }

      it { is_expected.to be(true) }
    end

    context "when split" do
      let(:field) { "split_body" }

      it { is_expected.to be(true) }
    end

    context "when a later pure rename and type rename precede an earlier conversion" do
      let(:field) { "chained_title" }

      it { is_expected.to be(true) }
    end
  end
end
