# frozen_string_literal: true

RSpec.describe DiscourseEvents::RegistrationExportsController do
  fab!(:host, :user)
  fab!(:cohost, :user)
  fab!(:event) { Fabricate(:event, user: host) }
  fab!(:registration) { Fabricate(:event_registration, event:) }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    event.update!(host_user_ids: [cohost.id])
  end

  def request_export(user)
    sign_in(user)
    post "/export_csv/export_entity.json",
         params: {
           entity: "event_registrations",
           args: {
             id: event.id,
           },
         }
    expect(response).to have_http_status(:ok)
    expect { Jobs::PrepareEventRegistrationExport.drain }.not_to change { Upload.count }
    export = UserExport.find_by!(user:)
    message = Nokogiri::HTML5.fragment(export.topic.first_post.cooked)
    URI(message.at_css("a[href*='registration-export.zip']")["href"]).request_uri
  end

  def download_rows(url)
    get url
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("application/zip")
    expect(response.headers["Cache-Control"]).to include("no-store")
    Zip::File.open_buffer(StringIO.new(response.body.b)) do |zip|
      csv =
        zip.read("event-registrations.csv").force_encoding("UTF-8").delete_prefix(Encodings::BOM)
      return CSV.parse(csv, headers: true)
    end
  end

  it "serves the requesting host’s ZIP until access changes or the link expires" do
    url = request_export(cohost)
    later = Fabricate(:event_registration, event:)
    cohost.update!(admin: true)
    rows = download_rows(url)
    expect(rows.headers).not_to include("email")
    expect(rows.map { |row| row["Notes"] }).to eq([registration.answers.fetch("notes")])
    expect(rows.map { |row| row["username"] }).not_to include(later.username)

    open_session do |visitor|
      visitor.get(url)
      expect(visitor.response).to have_http_status(:not_found)
      expect(visitor.response.headers["Content-Disposition"]).to be_nil
    end

    sign_in(host)
    get url
    expect(response).to have_http_status(:not_found)
    sign_in(cohost)
    event.update!(host_user_ids: [])
    get url
    expect(response).to have_http_status(:forbidden)

    event.update!(host_user_ids: [cohost.id])
    freeze_time 49.hours.from_now
    get url
    expect(response).to have_http_status(:not_found)
  end

  it "requires current admin privileges for the link that includes account emails" do
    cohost.update!(admin: true)
    url = request_export(cohost)
    expect(download_rows(url)["email"]).to eq([registration.email])
    cohost.update!(admin: false)
    get url
    expect(response).to have_http_status(:forbidden)
  end

  it "checks category visibility again and omits registrations erased before download" do
    url = request_export(cohost)
    DiscourseEvents::Events::EraseRegistrations.call(registration.user_id)
    expect(download_rows(url)).to be_empty
    event.post.topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
    get url
    expect(response).to have_http_status(:forbidden)
  end
end
