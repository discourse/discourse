# frozen_string_literal: true

RSpec.describe ONPDiff do
  describe "diff" do
    it "returns an empty array when there is no content to diff" do
      expect(ONPDiff.new("", "").diff).to eq([])
    end

    it "returns an array with the operation code for each element" do
      expect(ONPDiff.new("abcd", "abef").diff).to eq(
        [["a", :common], ["b", :common], ["e", :add], ["f", :add], ["c", :delete], ["d", :delete]],
      )
    end

    it "raises when comparison budget is exceeded" do
      diff = ONPDiff.new("abcd", "wxyz", comparison_budget_factor: 1, max_comparison_budget: 2)

      expect { diff.diff }.to raise_error(ONPDiff::DiffLimitExceeded)
      expect(diff.comparison_budget).to eq(2)
      expect(diff.comparisons_used).to eq(3)
    end
  end

  describe "short_diff" do
    it "returns an empty array when there is no content to diff" do
      expect(ONPDiff.new("", "").short_diff).to eq([])
    end

    it "returns an array with the operation code for each element" do
      expect(ONPDiff.new("abc", "acd").short_diff).to eq(
        [["a", :common], ["b", :delete], ["c", :common], ["d", :add]],
      )
    end

    it "returns an array with sequentially similar operations merged" do
      expect(ONPDiff.new("abcd", "abef").short_diff).to eq(
        [["ab", :common], ["ef", :add], ["cd", :delete]],
      )
    end
  end

  describe "paragraph_diff" do
    it "returns an empty array when there is no content to diff" do
      expect(ONPDiff.new("", "").paragraph_diff).to eq([])
    end

    it "returns an array with the operation code for each element" do
      expect(ONPDiff.new("abc", "acd").paragraph_diff).to eq(
        [["a", :common], ["b", :delete], ["c", :common], ["d", :add]],
      )
    end

    it "leaves dissimilar blocks as whole deletes and adds" do
      expect(ONPDiff.new("abcd", "abef").paragraph_diff).to eq(
        [["a", :common], ["b", :common], ["c", :delete], ["d", :delete], ["e", :add], ["f", :add]],
      )

      expect(ONPDiff.new("abcd", "abefg").paragraph_diff).to eq(
        [
          ["a", :common],
          ["b", :common],
          ["c", :delete],
          ["d", :delete],
          ["e", :add],
          ["f", :add],
          ["g", :add],
        ],
      )
    end

    it "pairs modified paragraphs by similarity over positional order" do
      scope = "<p>Scope. Read the policy before changing anything at all.</p>"
      old = "<p>Passwords must not be reused. Devices need a unique password.</p>"
      edited = "<p>Passwords must not be reused. Devices need a unique passcode.</p>"
      removed = "<p>Passwords must be 15 characters. Include one symbol.</p>"
      mfa = "<p>MFA is mandatory on every account.</p>"

      # An extra deleted paragraph used to be positionally paired with the
      # edit, word-diffing two unrelated paragraphs. The edit must pair with
      # its own replacement instead.
      expect(ONPDiff.new([scope, old, removed, mfa], [scope, edited, mfa]).paragraph_diff).to eq(
        [[scope, :common], [[old, edited], :mod], [removed, :delete], [mfa, :common]],
      )
    end

    it "keeps unrelated inserted paragraphs as whole adds" do
      scope = "<p>Scope. Read the policy before changing anything at all.</p>"
      old = "<p>Passwords must not be reused. Devices need a unique password.</p>"
      edited = "<p>Passwords must not be reused. Devices need a unique passcode.</p>"
      inserted = "<p>Unrelated inserted paragraph about backups and encryption.</p>"
      mfa = "<p>MFA is mandatory on every account.</p>"

      expect(ONPDiff.new([scope, old, mfa], [scope, edited, inserted, mfa]).paragraph_diff).to eq(
        [[scope, :common], [[old, edited], :mod], [inserted, :add], [mfa, :common]],
      )
    end

    it "never drops or reorders paragraphs" do
      sides = ->(ses) do
        before = ses.flat_map { |block, op| op == :mod ? [block[0]] : op == :add ? [] : [block] }
        after = ses.flat_map { |block, op| op == :mod ? [block[1]] : op == :delete ? [] : [block] }
        [before, after]
      end
      intro = "<p>Intro words for the policy here.</p>"
      intro_edited = "<p>Intro words for the policy today.</p>"
      joined = "<p>Alpha beta gamma delta. Epsilon zeta eta theta.</p>"
      first_half = "<p>Alpha beta gamma delta.</p>"
      second_half = "<p>Epsilon zeta eta theta.</p>"
      unrelated = "<p>Unrelated inserted paragraph about backups and encryption.</p>"

      [
        [[unrelated], [first_half, second_half]],
        [[intro, joined], [intro_edited, first_half, second_half]],
        [[intro, first_half, second_half], [joined, unrelated]],
      ].each do |before, after|
        expect(sides.(ONPDiff.new(before, after).paragraph_diff)).to eq([before, after])
      end
    end

    it "pairs a split paragraph with its first half" do
      joined = "<p>Alpha beta gamma delta. Epsilon zeta eta theta.</p>"
      first_half = "<p>Alpha beta gamma delta.</p>"
      second_half = "<p>Epsilon zeta eta theta.</p>"

      expect(ONPDiff.new([joined], [first_half, second_half]).paragraph_diff).to eq(
        [[[joined, first_half], :mod], [second_half, :add]],
      )
    end

    it "pairs edited paragraphs in scripts written without spaces" do
      today = "<p>今日は良い天気なので散歩に行きましょう</p>"
      today_edited = "<p>今日は良い天気なので公園に行きましょう</p>"
      tomorrow = "<p>明日は雨が降るので傘を持って行ってください</p>"
      tomorrow_edited = "<p>明日は雪が降るので傘を持って行ってください</p>"

      expect(ONPDiff.new([today, tomorrow], [today_edited, tomorrow_edited]).paragraph_diff).to eq(
        [[[today, today_edited], :mod], [[tomorrow, tomorrow_edited], :mod]],
      )
    end
  end

  describe "UTF-8 strings and Array token interning" do
    it "diffs multi-byte UTF-8 strings and reversed lengths accurately" do
      expect(ONPDiff.new("日本語テスト🚀", "日本語変更🔥!").short_diff).to eq(
        [["日本語", :common], ["変更🔥!", :add], ["テスト🚀", :delete]],
      )
      expect(ONPDiff.new("abcdef", "ab").short_diff).to eq([["ab", :common], ["cdef", :delete]])
    end

    it "does not raise on strings with invalid encoding" do
      expect { ONPDiff.new("a\xffb", "a\xfec").short_diff }.not_to raise_error
    end

    it "diffs String arrays correctly across paragraph_diff" do
      left = %w[<p>one</p> <p>two</p> <p>three</p>]
      right = %w[<p>one</p> <p>updated</p> <p>three</p>]
      expect(ONPDiff.new(left, right).paragraph_diff).to eq(
        [["<p>one</p>", :common], [%w[<p>two</p> <p>updated</p>], :mod], ["<p>three</p>", :common]],
      )
    end
  end
end
