# frozen_string_literal: true

require "rails_helper"

describe DiscourseNpnCritiqueEngagement::EditorsPicksGalleryController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:photographer) { Fabricate(:user, name: "Ansel Example") }
  fab!(:category)
  fab!(:birds_tag) { Fabricate(:tag, name: "birds") }
  fab!(:pick_tag) { Fabricate(:tag, name: "editors-pick") }
  fab!(:upload) { Fabricate(:image_upload, user: photographer, width: 2000, height: 1000) }
  fab!(:topic) do
    Fabricate(
      :topic,
      category: category,
      user: photographer,
      title: "Heron at first light",
      tags: [pick_tag, birds_tag],
      image_upload: upload,
      created_at: Time.zone.parse("2026-06-15 18:00"),
    )
  end
  fab!(:announcement, :topic)

  let(:year) { 2026 }

  before do
    SiteSetting.npn_critique_engagement_enabled = true
    SiteSetting.npn_critique_category = category.id.to_s
    SiteSetting.npn_year_end_categories = "birds:Birds:birds:"
    Discourse.redis.del("npn-editors-picks-copies-#{year}")
    Discourse.redis.del("npn-editors-picks-copies-front-page")
    DiscourseNpnCritiqueEngagement::YearEndPlace.create!(
      year: year,
      category: "birds",
      topic: topic,
      user: admin,
      place: 1,
    )
  end

  def publish(attrs = {})
    gallery =
      DiscourseNpnCritiqueEngagement::YearEndGallery.new(
        year: year,
        user: admin,
        topic: announcement,
        published_at: Time.zone.now,
        **attrs,
      )
    gallery.snapshot!
    gallery
  end

  def winner
    response.parsed_body["categories"].first["winners"].first
  end

  describe "GET /editors-picks" do
    def overview_category(label)
      response.parsed_body["categories"].find { |entry| entry["label"] == label }
    end

    it "shows each category's latest pick and links to all of its picks" do
      copy = Fabricate(:optimized_image, upload: upload, width: 1200, height: 600)
      older =
        Fabricate(
          :topic,
          category: category,
          tags: [pick_tag, birds_tag],
          image_upload: Fabricate(:image_upload),
          created_at: topic.created_at - 1.month,
        )
      Fabricate(
        :topic,
        category: category,
        tags: [birds_tag],
        image_upload: Fabricate(:image_upload),
        created_at: topic.created_at + 1.day,
      )

      get "/editors-picks.json"

      expect(response.status).to eq(200)
      birds = overview_category("Birds")
      expect(birds["pick"]).to include(
        "title" => topic.title,
        "photographer" => photographer.name,
        "url" => topic.relative_url,
      )
      expect(birds["pick"]["image"]["width"]).to eq(2000)
      expect(birds["pick"]["image"]["src"]).to end_with(copy.url)
      expect(response.body).not_to include(upload.url)
      expect(birds["url"]).to eq(
        "/filter?q=category%3A#{category.slug}%20tag%3Abirds%2Beditors-pick%20order%3Acreated",
      )
      expect(overview_category("Landscape")["pick"]).to eq(nil)

      topic.trash!
      get "/editors-picks.json"
      expect(overview_category("Birds")["pick"]["title"]).to eq(older.title)
    end

    it "keeps picks the viewer can't open off the page" do
      topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
      SiteSetting.npn_critique_category = topic.category_id.to_s

      get "/editors-picks.json"
      expect(overview_category("Birds")["pick"]).to eq(nil)

      sign_in(admin)
      get "/editors-picks.json"
      expect(overview_category("Birds")["pick"]["title"]).to eq(topic.title)
    end

    it "shows visitors the next pick when a member keeps theirs for members" do
      UserCustomField.create!(user: photographer, name: "npn_hide_from_visitors", value: "true")

      get "/editors-picks.json"
      expect(overview_category("Birds")["pick"]).to eq(nil)

      sign_in(moderator)
      get "/editors-picks.json"
      expect(overview_category("Birds")["pick"]["title"]).to eq(topic.title)
    end

    it "lists the published years, and unpublished ones for admins" do
      Fabricate(:optimized_image, upload: upload, width: 800, height: 400)
      copy = Fabricate(:optimized_image, upload: upload, width: 1200, height: 600)
      get "/editors-picks.json"
      expect(response.parsed_body["years"].map { |entry| entry["year"] }).to eq(
        (2018..2025).to_a.reverse,
      )

      sign_in(admin)
      get "/editors-picks.json"
      expect(response.parsed_body["years"].first).to include("year" => year, "draft" => true)
      expect(response.parsed_body["years"].first["tiles"]).to contain_exactly(end_with(copy.url))
      expect(response.body).not_to include(upload.url)

      publish
      sign_out
      get "/editors-picks.json"
      expect(response.parsed_body["years"].first).to include("year" => year, "draft" => false)
    end

    it "shows a year as square copies of its winners and asks for the missing ones" do
      Fabricate(:optimized_image, upload: upload, width: 1200, height: 600)
      Fabricate(:optimized_image, upload: upload, width: 800, height: 400)
      publish

      expect_enqueued_with(
        job: :npn_editors_picks_copies,
        args: {
          upload_ids: [],
          square_upload_ids: [upload.id],
        },
      ) { get "/editors-picks.json" }

      square = Fabricate(:optimized_image, upload: upload, width: 300, height: 300)
      get "/editors-picks.json"
      expect(response.parsed_body["years"].first["tiles"]).to contain_exactly(end_with(square.url))
    end

    it "leaves photographs visitors can't see out of the year's grid" do
      Fabricate(:optimized_image, upload: upload, width: 300, height: 300)
      publish
      UserCustomField.create!(user: photographer, name: "npn_hide_from_visitors", value: "true")

      get "/editors-picks.json"
      expect(response.parsed_body["years"].first["tiles"]).to eq([])

      sign_in(moderator)
      get "/editors-picks.json"
      expect(response.parsed_body["years"].first["tiles"].size).to eq(1)
    end

    it "gives search engines the picks and the years" do
      copy = Fabricate(:optimized_image, upload: upload, width: 1200, height: 600)
      get "/editors-picks", headers: { "HTTP_USER_AGENT" => "Googlebot/2.1" }

      expect(response.status).to eq(200)
      expect(response.body).to include(topic.title, copy.url, "/editors-picks/2025")
      expect(response.body).not_to include(upload.url)
      expect(response.body).to include(
        "rel=\"canonical\" href=\"#{Discourse.base_url}/editors-picks\"",
      )
    end
  end

  describe "the topic the page replaces" do
    before { SiteSetting.npn_editors_picks_replaced_topic_id = announcement.id }

    it "goes to the page from every address the topic has" do
      [
        announcement.relative_url,
        "#{announcement.relative_url}/1",
        "/t/#{announcement.id}",
      ].each do |address|
        get address
        expect(response.status).to eq(302)
        expect(response).to redirect_to("/editors-picks")
      end
    end

    it "leaves other topics, and the topic itself once the setting is cleared" do
      get topic.relative_url
      expect(response.status).to eq(200)

      SiteSetting.npn_editors_picks_replaced_topic_id = 0
      get announcement.relative_url
      expect(response.status).to eq(200)
    end
  end

  describe "GET /editors-picks/:year" do
    it "keeps an unpublished year to admins" do
      get "/editors-picks/#{year}.json"
      expect(response.status).to eq(404)

      sign_in(moderator)
      get "/editors-picks/#{year}.json"
      expect(response.status).to eq(404)

      sign_in(admin)
      get "/editors-picks/#{year}.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["draft"]).to eq(true)
      expect(winner["title"]).to eq(topic.title)
    end

    it "gives search engines and link previews the winners" do
      copy = Fabricate(:optimized_image, upload: upload, width: 1200, height: 600)
      publish
      get "/editors-picks/#{year}", headers: { "HTTP_USER_AGENT" => "Googlebot/2.1" }

      expect(response.status).to eq(200)
      expect(response.body).to include("#{topic.title}” by #{photographer.name}")
      expect(response.body).to include(copy.url)
      expect(response.body).not_to include(upload.url)
      expect(response.body).to include(
        "rel=\"canonical\" href=\"#{Discourse.base_url}/editors-picks/#{year}\"",
      )
    end

    it "returns 404 for a year with no picks" do
      get "/editors-picks/2001.json"
      expect(response.status).to eq(404)
    end

    it "shows a published year's winners with resized images and the topic to comment on" do
      SiteSetting.hide_user_profiles_from_public = false
      photographer.user_stat.update!(post_count: 1)
      Fabricate(:optimized_image, upload: upload, width: 800, height: 400)
      Fabricate(:optimized_image, upload: upload, width: 500, height: 500)
      Fabricate(:optimized_image, upload: upload, width: 1600, height: 800)
      publish(intro: "Thank you **everyone**")

      get "/editors-picks/#{year}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include(
        "draft" => false,
        "topic_url" => announcement.relative_url,
      )
      expect(response.parsed_body["intro"]).to include("<strong>everyone</strong>")
      expect(winner).to include(
        "place" => 1,
        "photographer" => photographer.name,
        "username" => photographer.username,
        "url" => topic.relative_url,
        "members_only" => false,
      )
      expect(winner["image"]).to include("width" => 2000, "height" => 1000)
      expect(winner["image"]["srcset"].scan(%r{ (\d+)w}).flatten).to eq(%w[800])
    end

    it "waits for a copy of a large photograph" do
      publish

      get "/editors-picks/#{year}.json"
      expect(winner["image"]).to eq(nil)
      expect(response.body).not_to include(upload.url)

      sign_in(admin)
      copy = Fabricate(:optimized_image, upload: upload, width: 1200, height: 600)
      get "/editors-picks/#{year}.json"
      expect(winner["image"]["src"]).to end_with(copy.url)
      expect(response.body).not_to include(upload.url)
    end

    it "shows a very tall photograph" do
      upload.update!(width: 600, height: 6000)
      copy = Fabricate(:optimized_image, upload: upload, width: 120, height: 1200)
      publish

      get "/editors-picks/#{year}.json"
      expect(winner["image"]["src"]).to end_with(copy.url)
      expect(response.body).not_to include(upload.url)
    end

    it "uses a small photograph as it is" do
      upload.update!(width: 1000, height: 1200)
      publish

      get "/editors-picks/#{year}.json"
      expect(winner["image"]["src"]).to end_with(upload.url)
    end

    it "links to profiles only for people who can open them" do
      SiteSetting.hide_user_profiles_from_public = true
      publish

      get "/editors-picks/#{year}.json"
      expect(winner).to include("photographer" => photographer.name, "username" => nil)

      sign_in(moderator)
      get "/editors-picks/#{year}.json"
      expect(winner["username"]).to eq(photographer.username)
    end

    it "keeps the published titles when a topic is renamed" do
      published_title = topic.title
      publish
      topic.update!(title: "A completely different title")

      get "/editors-picks/#{year}.json"
      expect(winner["title"]).to eq(published_title)
    end

    it "doesn't link to a topic the viewer can't open" do
      Fabricate(:optimized_image, upload: upload, width: 1200, height: 600)
      publish
      topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))

      get "/editors-picks/#{year}.json"
      expect(winner["url"]).to eq(nil)
      expect(winner["image"]).to be_present
    end

    it "keeps photographs from visitors when the member shares with members only" do
      Fabricate(:optimized_image, upload: upload, width: 1200, height: 600)
      publish
      UserCustomField.create!(
        user: photographer,
        name: DiscourseNpnCritiqueEngagement::EditorsPicksGallery::HIDDEN_FROM_VISITORS_FIELD,
        value: "true",
      )

      get "/editors-picks/#{year}.json"
      expect(winner).to include("members_only" => true, "image" => nil, "url" => nil)

      sign_in(moderator)
      get "/editors-picks/#{year}.json"
      expect(winner["members_only"]).to eq(false)
      expect(winner["image"]).to be_present
    end

    it "takes down the name and photograph of an anonymized member" do
      publish
      UserAnonymizer.new(photographer, admin).make_anonymous

      get "/editors-picks/#{year}.json"
      expect(winner).to include("photographer" => nil, "username" => nil, "image" => nil)
    end

    it "shows nothing of a winner whose account was closed" do
      publish
      topic.update!(user: Discourse.system_user, title: "Removed at the member’s request (1)")

      get "/editors-picks/#{year}.json"
      expect(winner).to include(
        "place" => 1,
        "title" => nil,
        "photographer" => nil,
        "username" => nil,
        "image" => nil,
      )

      get "/editors-picks/#{year}", headers: { "HTTP_USER_AGENT" => "Googlebot" }
      expect(response.body).to include("a former member")
      expect(response.body).not_to include("Heron at first light")
    end

    it "takes down an earlier year's Photographer of the Year whose account was closed" do
      archived = DiscourseNpnCritiqueEngagement::EditorsPicksGallery.archive[2025]
      get "/editors-picks/2025.json"
      expect(response.parsed_body["recognition"]).to be_present

      closed_id = archived["recognition"]["images"].first["topic_id"]
      Fabricate(:topic, id: closed_id, user: Discourse.system_user)

      get "/editors-picks/2025.json"
      expect(response.parsed_body["recognition"]).to eq(nil)
    end

    it "asks for resized copies once" do
      publish

      expect_enqueued_with(job: :npn_editors_picks_copies, args: { upload_ids: [upload.id] }) do
        get "/editors-picks/#{year}.json"
      end

      expect { get "/editors-picks/#{year}.json" }.not_to change {
        Jobs::NpnEditorsPicksCopies.jobs.size
      }
    end
  end

  describe "the announcement topic" do
    it "points to its year in the gallery" do
      Fabricate(:post, topic: announcement)
      get "/t/#{announcement.id}.json"
      expect(response.parsed_body).not_to have_key("npn_editors_picks_year")

      publish
      get "/t/#{announcement.id}.json"
      expect(response.parsed_body["npn_editors_picks_year"]).to eq(year)
    end
  end
end
