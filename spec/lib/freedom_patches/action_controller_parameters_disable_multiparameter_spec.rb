# frozen_string_literal: true

RSpec.describe DisableMultiparameterParameters do
  it "ignores Rails multiparameter keys when permitting scalar parameters" do
    params =
      ActionController::Parameters.new(
        "name" => "alice",
        "name(1)" => "a",
        "name(1i)" => "1",
        "name(2f)" => "2.5",
        "other" => "ignored",
      )

    expect(params.permit(:name).to_h).to eq("name" => "alice")
  end
end
