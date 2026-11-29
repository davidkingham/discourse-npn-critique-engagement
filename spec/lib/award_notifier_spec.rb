# frozen_string_literal: true

require "rails_helper"

describe DiscourseNpnCritiqueEngagement::AwardNotifier do
  fab!(:critique_category) { Fabricate(:category, name: "Image Critiques") }
  fab!(:photographer, :user)
  fab!(:critic, :user)
  fab!(:reader, :user)
  fab!(:topic) { Fabricate(:topic, category: critique_category, user: photographer) }
  fab!(:photo) { Fabricate(:post, topic: topic, user: photographer) }
  fab!(:critique) { Fabricate(:post, topic: topic, user: critic) }

  before do
    SiteSetting.npn_critique_engagement_enabled = true
    SiteSetting.npn_critique_category = critique_category.id.to_s
    SiteSetting.discourse_reactions_enabled = true
    SiteSetting.discourse_reactions_enabled_reactions =
      "heart|award-thoughtful|award-critique|award-helped-my-work"
  end

  def toggle(post, user, value)
    DiscourseReactions::ReactionManager.new(reaction_value: value, user: user, post: post).toggle!
  end

  def award_notifications(user = critic)
    Notification
      .where(user_id: user.id, notification_type: Notification.types[:custom])
      .select { |n| n.data_hash[:message] == described_class::MESSAGE }
  end

  def reaction_notifications(user = critic)
    Notification.where(user_id: user.id, notification_type: Notification.types[:reaction])
  end

  it "tells the critic which award they were given, once" do
    toggle(critique, reader, "award-critique")

    notification = award_notifications.first
    expect(award_notifications.size).to eq(1)
    expect(notification.topic_id).to eq(topic.id)
    expect(notification.post_number).to eq(critique.post_number)
    expect(notification.data_hash).to include(
      display_username: reader.username,
      award: "award-critique",
      award_label: "Valuable critique",
      topic_title: topic.title,
    )
    expect(reaction_notifications).to be_empty
  end

  it "leaves a plain like to the reactions plugin" do
    toggle(critique, reader, "heart")

    expect(award_notifications).to be_empty
  end

  it "removes the notification when the award is taken back" do
    toggle(critique, reader, "award-critique")
    toggle(critique, reader, "award-critique")

    expect(award_notifications).to be_empty
  end

  it "rewords the notification, rather than adding one, when the award is swapped" do
    toggle(critique, reader, "award-critique")
    toggle(critique, reader, "award-thoughtful")

    expect(award_notifications.size).to eq(1)
    expect(award_notifications.first.data_hash[:award]).to eq("award-thoughtful")
  end

  it "notifies once per giver" do
    toggle(critique, reader, "award-critique")
    toggle(critique, photographer, "award-helped-my-work")

    expect(award_notifications.map { |n| n.data_hash[:display_username] }).to contain_exactly(
      reader.username,
      photographer.username,
    )
  end

  it "says nothing about awards on the photographer's own replies or outside the category" do
    own_reply = Fabricate(:post, topic: topic, user: photographer)
    elsewhere = Fabricate(:post, topic: Fabricate(:topic, user: photographer), user: critic)
    Fabricate(:post, topic: elsewhere.topic, user: photographer)

    toggle(own_reply, reader, "award-critique")
    toggle(elsewhere, reader, "award-critique")

    expect(award_notifications(photographer)).to be_empty
    expect(award_notifications(critic)).to be_empty
  end

  it "stays quiet for a critic who has muted the giver" do
    MutedUser.create!(user_id: critic.id, muted_user_id: reader.id)

    toggle(critique, reader, "award-critique")

    expect(award_notifications).to be_empty
  end

  it "falls back to the generic reaction notification when switched off" do
    SiteSetting.npn_critique_award_notifications_enabled = false

    toggle(critique, reader, "award-critique")

    expect(award_notifications).to be_empty
    expect(reaction_notifications).to be_present
  end

  it "labels an award from the menu, then the badge map, then its name" do
    expect(described_class.label_for("award-critique")).to eq("Valuable critique")
    expect(described_class.label_for("trophy")).to eq("Valuable Critique")
    expect(described_class.label_for("award-brand-new")).to eq("Brand new")
  end
end
