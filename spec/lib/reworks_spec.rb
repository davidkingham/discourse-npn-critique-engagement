# frozen_string_literal: true

require "rails_helper"

describe DiscourseNpnCritiqueEngagement::Reworks do
  fab!(:critique_category) { Fabricate(:category, name: "Image Critiques") }
  fab!(:photographer, :user)
  fab!(:critic, :user)
  fab!(:topic) { Fabricate(:topic, category: critique_category, user: photographer) }
  fab!(:photo) { Fabricate(:post, topic: topic, user: photographer, created_at: 3.days.ago) }
  fab!(:upload)

  before do
    SiteSetting.npn_critique_engagement_enabled = true
    SiteSetting.npn_critique_category = critique_category.id.to_s
    SiteSetting.npn_critique_owner_only_awards = "award-helped-my-work"
  end

  def critique!(at: 2.days.ago)
    Fabricate(:post, topic: topic, user: critic, created_at: at)
  end

  def rework_reply!(at: 1.day.ago)
    Fabricate(:post, topic: topic, user: photographer, created_at: at, image_upload_id: upload.id)
  end

  def give(post, user, value)
    reaction =
      DiscourseReactions::Reaction.find_or_create_by!(
        post_id: post.id,
        reaction_value: value,
        reaction_type: :emoji,
      )
    DiscourseReactions::ReactionUser.create!(
      reaction_id: reaction.id,
      user_id: user.id,
      post_id: post.id,
    )
  end

  describe ".ask_who_helped?" do
    it "asks the photographer once they post a reworked image after a critique" do
      critique!
      rework_reply!

      expect(described_class.ask_who_helped?(topic.reload, photographer)).to eq(true)
    end

    it "asks after a revision shared through the revised-critique flow" do
      critique!
      topic.custom_fields[described_class::REVISION_COUNT_FIELD] = 1
      topic.save_custom_fields

      expect(described_class.ask_who_helped?(topic.reload, photographer)).to eq(true)
    end

    it "does not ask before there is a rework" do
      critique!

      expect(described_class.ask_who_helped?(topic.reload, photographer)).to eq(false)
    end

    it "does not count an image reposted before anyone critiqued" do
      rework_reply!(at: 2.days.ago)
      critique!(at: 1.day.ago)

      expect(described_class.ask_who_helped?(topic.reload, photographer)).to eq(false)
    end

    it "asks nobody but the photographer" do
      critique!
      rework_reply!

      expect(described_class.ask_who_helped?(topic.reload, critic)).to eq(false)
      expect(described_class.ask_who_helped?(topic.reload, nil)).to eq(false)
    end

    it "stops asking once the photographer has given the award that is theirs alone" do
      post = critique!
      rework_reply!
      give(post, photographer, "award-helped-my-work")

      expect(described_class.ask_who_helped?(topic.reload, photographer)).to eq(false)
    end

    it "keeps asking when the photographer gave only an ordinary award" do
      post = critique!
      rework_reply!
      give(post, photographer, "award-critique")

      expect(described_class.ask_who_helped?(topic.reload, photographer)).to eq(true)
    end

    it "does not ask outside the critique category or on a closed topic" do
      critique!
      rework_reply!

      topic.update!(closed: true)
      expect(described_class.ask_who_helped?(topic.reload, photographer)).to eq(false)

      topic.update!(closed: false, category: Fabricate(:category))
      expect(described_class.ask_who_helped?(topic.reload, photographer)).to eq(false)
    end
  end

  describe "topic view serializer" do
    def serialized_for(user)
      TopicViewSerializer.new(
        TopicView.new(topic.id, user),
        scope: user.guardian,
        root: false,
      ).as_json
    end

    before do
      critique!
      rework_reply!
    end

    it "flags the prompt for the photographer only" do
      expect(serialized_for(photographer)[:npn_critique_rework_prompt]).to eq(true)
      expect(serialized_for(critic).keys).not_to include(:npn_critique_rework_prompt)
    end

    it "is absent when the setting is off" do
      SiteSetting.npn_critique_rework_prompt_enabled = false

      expect(serialized_for(photographer).keys).not_to include(:npn_critique_rework_prompt)
    end
  end
end
