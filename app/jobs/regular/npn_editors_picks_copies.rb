# frozen_string_literal: true

module Jobs
  # Makes the resized copies the Editors' Picks gallery loads, so a page of
  # winners doesn't download full-size files.
  class NpnEditorsPicksCopies < ::Jobs::Base
    sidekiq_options queue: "low"

    def execute(args)
      gallery = DiscourseNpnCritiqueEngagement::EditorsPicksGallery

      ::Upload
        .where(id: args[:upload_ids])
        .includes(:optimized_images)
        .find_each do |upload|
          gallery
            .missing_sizes(upload, upload.optimized_images)
            .each do |size|
              width, height =
                ::ImageSizer.resize(upload.width, upload.height, max_width: size, max_height: size)
              upload.get_optimized_image(width, height)
            end
        end

      # Asking for a square crops the middle of the photograph.
      ::Upload
        .where(id: args[:square_upload_ids])
        .includes(:optimized_images)
        .find_each do |upload|
          if gallery.missing_square?(upload, upload.optimized_images)
            upload.get_optimized_image(gallery::TILE_SIZE, gallery::TILE_SIZE)
          end
        end

      # The banner may have been cached without these photographs.
      gallery.clear_announcement_cache
    end
  end
end
