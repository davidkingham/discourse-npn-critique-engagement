# frozen_string_literal: true

require "rails_helper"

describe DiscourseNpnCritiqueEngagement::YearEndController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:other_moderator, :moderator)
  fab!(:member, :user)
  fab!(:photographer, :user)
  fab!(:other_photographer, :user)
  fab!(:category)
  fab!(:pick_tag) { Fabricate(:tag, name: "editors-pick") }
  fab!(:landscape_tag) { Fabricate(:tag, name: "landscape") }
  fab!(:intimate_tag) { Fabricate(:tag, name: "intimate") }
  fab!(:grand_tag) { Fabricate(:tag, name: "grand") }
  fab!(:birds_tag) { Fabricate(:tag, name: "birds") }
  fab!(:bw_tag) { Fabricate(:tag, name: "black-and-white") }
  fab!(:landscape_group) { Fabricate(:group, name: "Landscape_Moderators") }

  let(:year) { 2026 }
  let(:in_year) { Time.zone.parse("2026-06-15 18:00") }

  before do
    SiteSetting.npn_critique_engagement_enabled = true
    SiteSetting.npn_critique_category = category.id.to_s
    SiteSetting.npn_year_end_categories =
      "grand-landscape:Grand Landscape:landscape,-intimate;landscape,grand:Landscape_Moderators|" \
        "intimate-landscape:Intimate Landscape:landscape,intimate:Landscape_Moderators|" \
        "avian:Avian:birds:|black-and-white:Black and White:black-and-white:"
    landscape_group.add(moderator)
  end

  def pick_topic(user, tags, created_at: in_year, genre: nil, picker: moderator)
    topic = Fabricate(:topic, category: category, user: user, tags: [pick_tag, *tags])
    Fabricate(:post, topic: topic, user: user)
    topic.update_columns(created_at: created_at)
    if genre
      note =
        topic.add_moderator_post(
          picker,
          nil,
          post_type: Post.types[:small_action],
          action_code: DiscourseNpnCritiqueEngagement::EditorsPick::ACTION_CODE,
        )
      note.custom_fields[DiscourseNpnCritiqueEngagement::EditorsPick::GENRE_FIELD] = genre
      note.save_custom_fields
    end
    topic
  end

  def listed_topic_ids
    response.parsed_body["category"]["picks"].map { |pick| pick["topic_id"] }
  end

  it "is staff-only" do
    sign_in(member)
    get "/moderate/year-end.json", params: { year: year }
    expect(response.status).to eq(403)
  end

  describe "listing a category's picks" do
    before { sign_in(moderator) }

    it "keeps to the pick year and splits landscape by the intimate tag" do
      grand = pick_topic(photographer, [landscape_tag])
      intimate = pick_topic(photographer, [landscape_tag, intimate_tag])
      pick_topic(photographer, [landscape_tag], created_at: Time.zone.parse("2025-12-10 18:00"))
      pick_topic(photographer, [landscape_tag], created_at: Time.zone.parse("2026-12-20 18:00"))
      unpicked = Fabricate(:topic, category: category, user: photographer, tags: [landscape_tag])
      unpicked.update_columns(created_at: in_year)

      get "/moderate/year-end.json", params: { year: year, category: "grand-landscape" }
      expect(response.status).to eq(200)
      expect(listed_topic_ids).to contain_exactly(grand.id)

      get "/moderate/year-end.json", params: { year: year, category: "intimate-landscape" }
      expect(listed_topic_ids).to contain_exactly(intimate.id)
    end

    it "counts a landscape tagged grand as Grand Landscape" do
      both = pick_topic(photographer, [landscape_tag, intimate_tag, grand_tag])
      grand_only = pick_topic(photographer, [landscape_tag, grand_tag])
      intimate = pick_topic(photographer, [landscape_tag, intimate_tag])

      get "/moderate/year-end.json", params: { year: year, category: "grand-landscape" }
      expect(listed_topic_ids).to contain_exactly(both.id, grand_only.id)

      get "/moderate/year-end.json", params: { year: year, category: "intimate-landscape" }
      expect(listed_topic_ids).to contain_exactly(both.id, intimate.id)
    end

    it "leaves out a pick the moderator made for another genre" do
      for_birds = pick_topic(photographer, [landscape_tag, birds_tag], genre: "birds")
      undeclared = pick_topic(photographer, [landscape_tag, birds_tag])

      get "/moderate/year-end.json", params: { year: year, category: "grand-landscape" }
      expect(listed_topic_ids).to contain_exactly(undeclared.id)

      get "/moderate/year-end.json", params: { year: year, category: "avian" }
      expect(listed_topic_ids).to contain_exactly(for_birds.id, undeclared.id)
    end

    it "leaves off picks another category's moderators made" do
      bird_group = Fabricate(:group, name: "Bird_Moderators")
      bird_group.add(other_moderator)
      SiteSetting.npn_year_end_categories =
        "grand-landscape:Grand Landscape:landscape,-intimate;landscape,grand:Landscape_Moderators|" \
          "avian:Avian:birds:Bird_Moderators"
      former_moderator = Fabricate(:moderator)

      by_landscape_mod = pick_topic(photographer, [landscape_tag], genre: "landscape")
      by_bird_mod =
        pick_topic(
          photographer,
          [landscape_tag, birds_tag],
          genre: "landscape",
          picker: other_moderator,
        )
      only_fits_here =
        pick_topic(other_photographer, [landscape_tag], genre: "landscape", picker: other_moderator)
      by_admin = pick_topic(photographer, [landscape_tag], genre: "landscape", picker: admin)
      by_former =
        pick_topic(photographer, [landscape_tag], genre: "landscape", picker: former_moderator)
      unknown = pick_topic(photographer, [landscape_tag])

      tagged_by_bird_mod = pick_topic(other_photographer, [landscape_tag, birds_tag])
      PostRevision.create!(
        user: other_moderator,
        post: tagged_by_bird_mod.first_post,
        number: 2,
        modifications: {
          "tags" => [%w[birds landscape], %w[birds editors-pick landscape]],
        },
      )

      get "/moderate/year-end.json", params: { year: year, category: "grand-landscape" }
      expect(listed_topic_ids).to contain_exactly(
        by_landscape_mod.id,
        by_admin.id,
        by_former.id,
        unknown.id,
        only_fits_here.id,
      )

      SiteSetting.npn_year_end_filter_by_picker = false
      get "/moderate/year-end.json", params: { year: year, category: "grand-landscape" }
      expect(listed_topic_ids).to include(by_bird_mod.id, tagged_by_bird_mod.id)
    end

    it "counts a former moderator's picks for the category named in the setting" do
      Fabricate(:group, name: "Bird_Moderators").add(other_moderator)
      SiteSetting.npn_year_end_categories =
        "grand-landscape:Grand Landscape:landscape,-intimate;landscape,grand:Landscape_Moderators|" \
          "avian:Avian:birds:Bird_Moderators"
      former_moderator = Fabricate(:user)
      SiteSetting.npn_year_end_former_moderators = "#{former_moderator.username}:avian"

      fits_both = pick_topic(photographer, [landscape_tag, birds_tag], picker: former_moderator)
      PostRevision.create!(
        user: former_moderator,
        post: fits_both.first_post,
        number: 2,
        modifications: {
          "tags" => [%w[birds landscape], %w[birds editors-pick landscape]],
        },
      )

      get "/moderate/year-end.json", params: { year: year, category: "grand-landscape" }
      expect(listed_topic_ids).not_to include(fits_both.id)

      get "/moderate/year-end.json", params: { year: year, category: "avian" }
      expect(listed_topic_ids).to include(fits_both.id)
    end

    it "keeps attribute categories like black and white across genres" do
      bw_bird = pick_topic(photographer, [birds_tag, bw_tag], genre: "birds")

      get "/moderate/year-end.json", params: { year: year, category: "black-and-white" }
      expect(listed_topic_ids).to contain_exactly(bw_bird.id)
    end

    it "shows the latest revised image where there is one" do
      revised = pick_topic(photographer, [birds_tag])
      plain = pick_topic(other_photographer, [birds_tag])
      upload = Fabricate(:image_upload, user: photographer)
      revised.custom_fields[
        DiscourseNpnCritiqueEngagement::YearEnd::REVISED_UPLOAD_FIELD
      ] = upload.id
      revised.save_custom_fields

      get "/moderate/year-end.json", params: { year: year, category: "avian" }
      picks = response.parsed_body["category"]["picks"].index_by { |pick| pick["topic_id"] }
      expect(picks[revised.id]["revised"]).to eq(true)
      expect(picks[revised.id]["image_url"]).to include(upload.url)
      expect(picks[plain.id]["revised"]).to eq(false)
    end

    it "shows the revision the author put at the top of the post" do
      topic = pick_topic(photographer, [birds_tag])
      preferred = Fabricate(:image_upload, user: photographer, color: "red").tap(&:save!)
      last_uploaded = Fabricate(:image_upload, user: photographer, color: "blue").tap(&:save!)
      topic.custom_fields[
        DiscourseNpnCritiqueEngagement::YearEnd::REVISED_UPLOAD_FIELD
      ] = last_uploaded.id
      topic.save_custom_fields
      topic.first_post.update_columns(raw: <<~MD)
        <!-- revised-critique-image:begin -->
        ### Revision 2 (latest)

        ![Revision 1|100x200](#{preferred.short_url})

        ### Revision 1

        ![Revision 2|100x200](#{last_uploaded.short_url})
        <!-- revised-critique-image:end -->
      MD

      get "/moderate/year-end.json", params: { year: year, category: "avian" }
      pick = response.parsed_body["category"]["picks"].find { |p| p["topic_id"] == topic.id }
      expect(pick["image_url"]).to include(preferred.url)
    end

    it "shows the Weekly Challenge theme saved on the entry" do
      entry = pick_topic(photographer, [birds_tag])
      other = pick_topic(other_photographer, [birds_tag])
      entry.custom_fields[
        DiscourseNpnCritiqueEngagement::YearEnd::CHALLENGE_TITLE_FIELD
      ] = "Shadows"
      entry.save_custom_fields

      get "/moderate/year-end.json", params: { year: year, category: "avian" }
      picks = response.parsed_body["category"]["picks"].index_by { |pick| pick["topic_id"] }
      expect(picks[entry.id]["challenge_title"]).to eq("Shadows")
      expect(picks[other.id]["challenge_title"]).to be_nil
    end

    it "leaves out Year-End Showcase entries" do
      allow(DiscourseNpnCritiqueEngagement::EditorsPick).to receive(
        :showcase_challenge_ids,
      ).and_return(["21786"])
      showcase = pick_topic(photographer, [birds_tag])
      showcase.custom_fields["npn_wordpress_challenge_id"] = "21786"
      showcase.save_custom_fields
      kept = pick_topic(other_photographer, [birds_tag])

      get "/moderate/year-end.json", params: { year: year, category: "avian" }
      expect(listed_topic_ids).to contain_exactly(kept.id)
    end

    it "only lists eligible members when eligible groups are set" do
      active = Fabricate(:group)
      active.add(photographer)
      SiteSetting.npn_year_end_eligible_groups = active.id.to_s
      kept = pick_topic(photographer, [birds_tag])
      pick_topic(other_photographer, [birds_tag])

      get "/moderate/year-end.json", params: { year: year, category: "avian" }
      expect(listed_topic_ids).to contain_exactly(kept.id)
    end
  end

  describe "building the shortlist" do
    let!(:first) { pick_topic(photographer, [landscape_tag]) }
    let!(:second) { pick_topic(other_photographer, [landscape_tag]) }

    it "stars, ranks, reorders, and unranks" do
      sign_in(moderator)

      put "/moderate/year-end/entry.json",
          params: {
            year: year,
            category: "grand-landscape",
            topic_id: first.id,
            state: "possible",
          }
      expect(response.status).to eq(200)

      put "/moderate/year-end/order.json",
          params: {
            year: year,
            category: "grand-landscape",
            topic_ids: [second.id, first.id],
          }
      expect(response.status).to eq(200)
      ranks =
        DiscourseNpnCritiqueEngagement::YearEndEntry
          .for_category(year, "grand-landscape")
          .pluck(:topic_id, :rank)
          .to_h
      expect(ranks).to eq(second.id => 1, first.id => 2)

      put "/moderate/year-end/order.json",
          params: {
            year: year,
            category: "grand-landscape",
            topic_ids: [first.id],
          }
      ranks =
        DiscourseNpnCritiqueEngagement::YearEndEntry
          .for_category(year, "grand-landscape")
          .pluck(:topic_id, :rank)
          .to_h
      expect(ranks).to eq(first.id => 1, second.id => nil)
    end

    it "caps the top list" do
      sign_in(moderator)
      SiteSetting.npn_year_end_top_count = 1

      put "/moderate/year-end/order.json",
          params: {
            year: year,
            category: "grand-landscape",
            topic_ids: [first.id, second.id],
          }
      expect(response.status).to eq(422)
    end

    it "refuses topics that aren't the category's picks" do
      sign_in(moderator)
      bird = pick_topic(photographer, [birds_tag])

      put "/moderate/year-end/order.json",
          params: {
            year: year,
            category: "grand-landscape",
            topic_ids: [bird.id],
          }
      expect(response.status).to eq(400)
    end

    it "lets only the category's group edit, once the group has members" do
      sign_in(other_moderator)

      put "/moderate/year-end/order.json",
          params: {
            year: year,
            category: "grand-landscape",
            topic_ids: [first.id],
          }
      expect(response.status).to eq(403)

      bird = pick_topic(photographer, [birds_tag])
      put "/moderate/year-end/order.json",
          params: {
            year: year,
            category: "avian",
            topic_ids: [bird.id],
          }
      expect(response.status).to eq(200)
    end

    it "keeps each moderator's list separate" do
      landscape_group.add(other_moderator)

      sign_in(moderator)
      put "/moderate/year-end/order.json",
          params: {
            year: year,
            category: "grand-landscape",
            topic_ids: [first.id, second.id],
          }

      sign_in(other_moderator)
      put "/moderate/year-end/order.json",
          params: {
            year: year,
            category: "grand-landscape",
            topic_ids: [second.id],
          }
      expect(response.status).to eq(200)

      lists =
        DiscourseNpnCritiqueEngagement::YearEndEntry
          .for_category(year, "grand-landscape")
          .order(:user_id, :rank)
          .pluck(:user_id, :topic_id, :rank)
      expect(lists).to contain_exactly(
        [moderator.id, first.id, 1],
        [moderator.id, second.id, 2],
        [other_moderator.id, second.id, 1],
      )

      get "/moderate/year-end.json", params: { year: year, category: "grand-landscape" }
      mine = response.parsed_body["category"]["picks"].select { |pick| pick["rank"] }
      expect(mine.map { |pick| pick["topic_id"] }).to eq([second.id])
    end

    it "marks a list done and reopens it" do
      sign_in(moderator)

      put "/moderate/year-end/submit.json", params: { year: year, category: "grand-landscape" }
      expect(response.parsed_body["submitted"]["submitted_at"]).to be_present

      put "/moderate/year-end/submit.json",
          params: {
            year: year,
            category: "grand-landscape",
            done: false,
          }
      expect(response.parsed_body["submitted"]).to be_nil
    end
  end

  describe "overview, places, and the winners topic" do
    let!(:grand) { pick_topic(photographer, [landscape_tag]) }
    let!(:bird) { pick_topic(photographer, [birds_tag]) }
    let!(:bird_two) { pick_topic(other_photographer, [birds_tag]) }

    before do
      [["grand-landscape", grand], ["avian", bird]].each do |cat, topic|
        DiscourseNpnCritiqueEngagement::YearEndEntry.create!(
          year: year,
          category: cat,
          topic: topic,
          user: moderator,
          rank: 1,
        )
      end
      DiscourseNpnCritiqueEngagement::YearEndEntry.create!(
        year: year,
        category: "avian",
        topic: bird_two,
        user: moderator,
        rank: 2,
      )
    end

    it "is admin-only" do
      sign_in(moderator)
      get "/moderate/year-end/overview.json", params: { year: year }
      expect(response.status).to eq(403)
    end

    it "combines the moderators' lists, most chosen first" do
      DiscourseNpnCritiqueEngagement::YearEndEntry.create!(
        year: year,
        category: "avian",
        topic: bird_two,
        user: other_moderator,
        rank: 1,
        note: "Lovely light",
      )
      sign_in(admin)

      get "/moderate/year-end/overview.json", params: { year: year }

      avian = response.parsed_body["categories"].find { |cat| cat["key"] == "avian" }
      expect(avian["entries"].map { |entry| entry["topic_id"] }).to eq([bird_two.id, bird.id])
      votes = avian["entries"].first["votes"]
      expect(votes.map { |vote| [vote["username"], vote["rank"]] }).to contain_exactly(
        [other_moderator.username, 1],
        [moderator.username, 2],
      )
      expect(avian["moderators"].map { |mod| mod["username"] }).to contain_exactly(
        moderator.username,
        other_moderator.username,
      )
    end

    it "flags photographers on more than one list" do
      sign_in(admin)
      get "/moderate/year-end/overview.json", params: { year: year }

      expect(response.status).to eq(200)
      avian = response.parsed_body["categories"].find { |cat| cat["key"] == "avian" }
      flagged = avian["entries"].find { |entry| entry["topic_id"] == bird.id }
      expect(flagged["also_in"].map { |other| other["category"] }).to eq(["grand-landscape"])
      expect(flagged["activity"]["picks"]).to eq(2)
    end

    it "lets a member win in only one category, except black and white" do
      sign_in(admin)

      put "/moderate/year-end/place.json",
          params: {
            year: year,
            category: "grand-landscape",
            topic_id: grand.id,
            place: 2,
          }
      expect(response.status).to eq(200)

      put "/moderate/year-end/place.json",
          params: {
            year: year,
            category: "avian",
            topic_id: bird.id,
            place: 1,
          }
      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to include("Grand Landscape")

      bw = pick_topic(photographer, [birds_tag, bw_tag])
      put "/moderate/year-end/place.json",
          params: {
            year: year,
            category: "black-and-white",
            topic_id: bw.id,
            place: 1,
          }
      expect(response.status).to eq(200)
    end

    it "keeps one entry per place and builds the winners topic" do
      sign_in(admin)

      put "/moderate/year-end/place.json",
          params: {
            year: year,
            category: "avian",
            topic_id: bird.id,
            place: 1,
          }
      put "/moderate/year-end/place.json",
          params: {
            year: year,
            category: "avian",
            topic_id: bird_two.id,
            place: 1,
          }

      places =
        DiscourseNpnCritiqueEngagement::YearEndPlace
          .where(year: year, category: "avian")
          .pluck(:topic_id, :place)
          .to_h
      expect(places).to eq(bird_two.id => 1)

      get "/moderate/year-end/winners.json", params: { year: year }
      raw = response.parsed_body["raw"]
      expect(raw).to include("# Avian")
      expect(raw).to include("### First Place")
      expect(raw).to include("by @#{other_photographer.username}")
      expect(raw).not_to include("# Grand Landscape")
    end

    it "uses the latest revised image in the winners topic" do
      upload = Fabricate(:image_upload, user: other_photographer)
      bird_two.custom_fields[
        DiscourseNpnCritiqueEngagement::YearEnd::REVISED_UPLOAD_FIELD
      ] = upload.id
      bird_two.save_custom_fields
      DiscourseNpnCritiqueEngagement::YearEndPlace.create!(
        year: year,
        category: "avian",
        topic: bird_two,
        user: admin,
        place: 1,
      )

      sign_in(admin)
      get "/moderate/year-end/winners.json", params: { year: year }
      expect(response.parsed_body["raw"]).to include(upload.reload.short_url)
    end

    describe "the gallery page" do
      def place(topic, position)
        put "/moderate/year-end/place.json",
            params: {
              year: year,
              category: "avian",
              topic_id: topic.id,
              place: position,
            }
        expect(response.status).to eq(200)
      end

      def published_titles
        get "/editors-picks/#{year}.json"
        response.parsed_body["categories"].flat_map do |category|
          category["winners"].map { |winner| winner["title"] }
        end
      end

      def announcement
        get "/site.json"
        response.parsed_body["npn_editors_picks_announcement"]
      end

      it "messages each winner once, from the admin who published" do
        Jobs.run_immediately!
        sign_in(admin)
        place(bird, 1)

        expect {
          put "/moderate/year-end/gallery.json", params: { year: year, publish: true }
        }.to change { Topic.where(archetype: Archetype.private_message).count }.by(1)

        message = Topic.where(archetype: Archetype.private_message).last
        expect(message.user).to eq(admin)
        expect(message.topic_allowed_users.pluck(:user_id)).to include(bird.user_id)
        expect(message.first_post.raw).to include("First Place", bird.title)

        delete "/moderate/year-end/gallery.json", params: { year: year }
        expect {
          put "/moderate/year-end/gallery.json", params: { year: year, publish: true }
        }.not_to change { Topic.where(archetype: Archetype.private_message).count }
      end

      it "announces a published year on every page until the days are up" do
        sign_in(admin)
        upload = Fabricate(:image_upload, width: 4000, height: 2000)
        upload.save!
        bird.update!(image_upload: upload)
        place(bird, 1)
        expect(announcement).to eq(nil)

        put "/moderate/year-end/gallery.json", params: { year: year, publish: true }
        sign_out
        expect(announcement).to eq("year" => year, "photos" => [])

        Jobs::NpnEditorsPicksCopies.new.execute(square_upload_ids: [upload.id])
        square = upload.optimized_images.reload.sole
        expect(announcement["photos"]).to contain_exactly(end_with(square.url))

        SiteSetting.npn_editors_picks_banner_days = 0
        sign_in(member)
        expect(announcement).to eq(nil)

        SiteSetting.npn_editors_picks_banner_days = 14
        freeze_time(15.days.from_now)
        DiscourseNpnCritiqueEngagement::EditorsPicksGallery.clear_announcement_cache
        expect(announcement).to eq(nil)
      end

      it "shows the Nature Photographer of the Year on the page and in the winners topic" do
        sign_in(admin)
        place(bird, 1)
        winner = Fabricate(:user, name: "Pat Example")
        ranked_photo = pick_topic(winner, [birds_tag], created_at: in_year - 2.days)
        newer_photo = pick_topic(winner, [birds_tag], created_at: in_year)
        [ranked_photo, newer_photo].each do |topic|
          topic.update!(image_upload: Fabricate(:image_upload, user: winner))
        end
        DiscourseNpnCritiqueEngagement::YearEndEntry.create!(
          year: year,
          category: "avian",
          topic: ranked_photo,
          user: moderator,
          rank: 3,
        )

        put "/moderate/year-end/gallery.json",
            params: {
              year: year,
              recognition_username: "nobody_by_that_name",
              recognition_text: "x",
            }
        expect(response.status).to eq(422)

        put "/moderate/year-end/gallery.json",
            params: {
              year: year,
              recognition_username: "@#{winner.username}",
              recognition_text: "First paragraph.\n\nSecond paragraph.",
            }
        expect(response.status).to eq(200)
        expect(response.parsed_body["recognition_username"]).to eq(winner.username)

        get "/editors-picks/#{year}.json"
        expect(response.parsed_body["recognition"]).to include(
          "heading" => "Nature Photographer of the Year",
          "photographer" => "Pat Example",
          "username" => winner.username,
          "text" => ["First paragraph.", "Second paragraph."],
        )
        expect(response.parsed_body["recognition"]["images"].map { |i| i["title"] }).to eq(
          [ranked_photo.title, newer_photo.title],
        )

        get "/moderate/year-end/winners.json", params: { year: year }
        expect(response.parsed_body["raw"]).to include(
          "## Nature Photographer of the Year: Pat Example",
          "@#{winner.username}",
          "Second paragraph.",
          "![#{ranked_photo.title}",
        )

        put "/moderate/year-end/gallery.json", params: { year: year, recognition_username: "" }
        get "/editors-picks/#{year}.json"
        expect(response.parsed_body["recognition"]).to be_nil
      end

      it "stops announcing a year that is unpublished" do
        sign_in(admin)
        place(bird, 1)
        put "/moderate/year-end/gallery.json", params: { year: year, publish: true }
        expect(announcement).to be_present

        delete "/moderate/year-end/gallery.json", params: { year: year }
        expect(announcement).to eq(nil)
      end

      it "leaves photographs kept from visitors out of the announcement" do
        sign_in(admin)
        bird.update!(image_upload: Fabricate(:image_upload))
        bird.user.custom_fields["npn_hide_from_visitors"] = true
        bird.user.save_custom_fields
        place(bird, 1)
        put "/moderate/year-end/gallery.json", params: { year: year, publish: true }

        expect(announcement).to eq("year" => year, "photos" => [])

        bird.user.custom_fields.delete("npn_hide_from_visitors")
        bird.user.save_custom_fields
        DiscourseNpnCritiqueEngagement::EditorsPicksGallery.clear_announcement_cache
        expect(announcement["photos"].size).to eq(1)
      end

      it "is admin-only" do
        sign_in(moderator)
        put "/moderate/year-end/gallery.json", params: { year: year, publish: true }
        expect(response.status).to eq(403)
        delete "/moderate/year-end/gallery.json", params: { year: year }
        expect(response.status).to eq(403)
      end

      it "saves a draft, publishes, follows place changes, and unpublishes" do
        announcement = Fabricate(:topic)
        sign_in(admin)
        place(bird, 1)

        put "/moderate/year-end/gallery.json",
            params: {
              year: year,
              intro: "Hello",
              topic_url: announcement.url,
            }
        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(
          "published_at" => nil,
          "topic_url" => announcement.url,
          "intro" => "Hello",
          "recognition_username" => nil,
          "recognition_text" => nil,
        )

        put "/moderate/year-end/gallery.json", params: { year: year, publish: true }
        expect(response.parsed_body["published_at"]).to be_present
        expect(published_titles).to eq([bird.title])

        place(bird_two, 1)
        expect(published_titles).to eq([bird_two.title])

        delete "/moderate/year-end/gallery.json", params: { year: year }
        expect(response.parsed_body["published_at"]).to eq(nil)
        sign_in(member)
        get "/editors-picks/#{year}.json"
        expect(response.status).to eq(404)
      end

      it "won't publish without winners, link an unknown topic, or change an archived year" do
        sign_in(admin)

        put "/moderate/year-end/gallery.json", params: { year: year, publish: true }
        expect(response.status).to eq(422)

        put "/moderate/year-end/gallery.json", params: { year: year, topic_url: "/t/nope/99999999" }
        expect(response.status).to eq(422)

        put "/moderate/year-end/gallery.json", params: { year: 2025 }
        expect(response.status).to eq(400)
      end
    end
  end
end
