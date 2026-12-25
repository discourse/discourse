# frozen_string_literal: true

RSpec.describe CensoredWordsValidator do
  let(:value) { "some new bad text" }
  let(:record) { Fabricate(:post, raw: "this is a test") }
  let(:attribute) { :raw }

  describe "#validate_each" do
    it "skips watched_words queries when value is blank" do
      record
      queries =
        track_sql_queries do
          described_class.new(attributes: :test).validate_each(record, attribute, "")
        end
      expect(queries.select { |query| query.include?('"watched_words"') }).to be_empty
    end

    context "when there are censored words for action" do
      let!(:watched_word) do
        Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "bad")
      end

      context "when compiled_regexps_for_action is empty" do
        before { WordWatcher.stubs(:compiled_regexps_for_action).returns([]) }

        it "adds no errors to the record" do
          validate
          expect(record.errors.empty?).to eq(true)
        end
      end

      context "when compiled_regexps_for_action is not empty" do
        context "when the new value does not contain the watched word" do
          let(:value) { "some new good text" }

          it "adds no errors to the record" do
            validate
            expect(record.errors.empty?).to eq(true)
          end
        end

        context "when the new value does contain the watched word" do
          let(:value) { "some new bad text" }

          it "adds errors to the record" do
            validate
            expect(record.errors.empty?).to eq(false)
          end
        end
      end
    end
  end

  def validate
    described_class.new(attributes: :test).validate_each(record, attribute, value)
  end
end
