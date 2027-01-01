# frozen_string_literal: true

module Jobs
  # Sends each winner of a newly published year one personal message, from the
  # admin who published it, listing their places and linking to the page.
  class NpnYearEndNotifyWinners < ::Jobs::Base
    def execute(args)
      gallery = DiscourseNpnCritiqueEngagement::YearEndGallery.find_by(id: args[:gallery_id])
      return if gallery.nil? || !gallery.published? || gallery.winners_notified_at.present?

      gallery.update_columns(winners_notified_at: Time.zone.now)
      DiscourseNpnCritiqueEngagement::YearEnd
        .winner_messages(gallery)
        .each do |user, raw|
          PostCreator.create!(
            gallery.user,
            title:
              I18n.t("npn_critique_engagement.year_end.winner_message.title", year: gallery.year),
            raw: raw,
            archetype: Archetype.private_message,
            target_usernames: user.username,
            skip_validations: true,
          )
        rescue => e
          Rails.logger.warn(
            "NPN critique engagement: year-end message to #{user.username} failed: #{e.message}",
          )
        end
    end
  end
end
