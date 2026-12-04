# frozen_string_literal: true

RSpec.describe Post do
  before { enable_current_plugin }

  def nested_details(depth)
    source = "Innermost content"
    depth.times { |index| source = "[details=\"Level #{index + 1}\"]\n\n#{source}\n\n[/details]" }
    source
  end

  def validation_errors_for(source)
    post = Fabricate.build(:post, raw: source)
    post.valid?
    post.errors[:base]
  end

  def depth_error(limit)
    I18n.t("details.max_nesting_depth_exceeded", max_depth: limit)
  end

  let(:limit) { DiscourseDetails::MAX_NESTING_DEPTH }

  it "allows nesting at the maximum depth" do
    expect(validation_errors_for(nested_details(limit))).not_to include(depth_error(limit))
  end

  it "rejects nesting beyond the maximum depth" do
    expect(validation_errors_for(nested_details(limit + 1))).to include(depth_error(limit))
  end

  it "allows sibling details at the maximum depth" do
    source = "#{nested_details(limit)}\n\n#{nested_details(limit)}"

    expect(validation_errors_for(source)).not_to include(depth_error(limit))
  end

  it "does not reject existing posts with unchanged raw content" do
    post = Fabricate(:post)
    post.update_column(:raw, nested_details(limit + 1))
    post.reload

    post.valid?

    expect(post.errors[:base]).not_to include(depth_error(limit))
  end
end
