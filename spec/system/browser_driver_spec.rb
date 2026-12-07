# frozen_string_literal: true

RSpec.describe "System browser integration" do
  fab!(:user)

  it "waits for a tracked AJAX response after clicking" do
    visit "/"
    page.execute_script(<<~JS)
      const status = document.createElement("output");
      status.id = "driver-settlement-status";
      status.textContent = "Waiting";
      const button = document.createElement("button");
      button.type = "button";
      button.textContent = "Check driver settlement";
      document.body.append(button, status);

      let releaseRequest;
      const clientSettled = window.clientSettled;
      window.clientSettled = (timeout) => {
        const settled = clientSettled(timeout);
        if (releaseRequest) {
          releaseRequest();
          releaseRequest = undefined;
        }
        return settled;
      };

      button.addEventListener("click", () => {
        window.jQuery.ajax({
          url: "/robots.txt?driver-settlement",
          xhr() {
            const request = new XMLHttpRequest();
            const send = request.send.bind(request);
            request.send = (...args) => { releaseRequest = () => send(...args); };
            return request;
          },
          success() {
            status.textContent = "Response received";
          }
        });
      });
    JS

    click_button "Check driver settlement"

    expect(
      page.evaluate_script('document.querySelector("#driver-settlement-status").textContent'),
    ).to eq("Response received")
  end

  it "clears the Discourse login session on reset" do
    sign_in(user)
    visit "/robots.txt"
    session_status = <<~JS
      const done = arguments[arguments.length - 1];
      fetch("/session/current.json").then((response) => done(response.status));
    JS
    expect(page.evaluate_async_script(session_status)).to eq(200)

    Capybara.reset_sessions!
    visit "/robots.txt"

    expect(page.evaluate_async_script(session_status)).to eq(404)
  end
end
