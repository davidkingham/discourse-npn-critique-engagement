# frozen_string_literal: true

DiscourseNpnCritiqueEngagement::Engine.routes.draw do
  get "/critique-engagement/leaderboard" => "leaderboards#show"
  get "/critique-engagement/hall-of-fame" => "leaderboards#hall_of_fame"
  get "/critique-engagement/impact" => "impact#show"

  # Every homepage lane in one request; /feed/latest paginates the closing
  # Latest lane for its infinite scroll.
  get "/critique-engagement/feed" => "fair_feed#index"
  get "/critique-engagement/feed/latest" => "fair_feed#latest"

  # The public Editors' Picks gallery, one page per year.
  get "/editors-picks" => "editors_picks_gallery#index"
  get "/editors-picks/:year" => "editors_picks_gallery#show", :constraints => { year: /\d{4}/ }

  # Moderator tools live under /moderate — the dashboard at the root, the
  # work surfaces beneath it.
  get "/moderate" => "moderate#show"
  get "/moderate/editors-picks" => "editors_picks#show"
  post "/moderate/editors-picks/pick" => "editors_picks#pick"
  post "/moderate/editors-picks/unpick" => "editors_picks#unpick"
  post "/moderate/editors-picks/no-pick" => "editors_picks#no_pick"
  delete "/moderate/editors-picks/no-pick" => "editors_picks#undo_no_pick"
  get "/moderate/outreach" => "editors_picks#page_shell"

  # Year-end Editors' Picks: category shortlists, then the admin overview
  # where the winners are placed and the announcement is built.
  get "/moderate/year-end" => "year_end#show"
  get "/moderate/year-end/overview" => "year_end#overview"
  get "/moderate/year-end/winners" => "year_end#winners"
  put "/moderate/year-end/entry" => "year_end#entry"
  put "/moderate/year-end/order" => "year_end#order"
  put "/moderate/year-end/submit" => "year_end#submit"
  put "/moderate/year-end/place" => "year_end#place"
  put "/moderate/year-end/gallery" => "year_end#save_gallery"
  delete "/moderate/year-end/gallery" => "year_end#unpublish_gallery"
  get "/moderate/report" => "editors_picks#page_shell"

  # The tools briefly shipped under /critique-engagement — keep early
  # bookmarks working.
  get "/critique-engagement/editors-picks", to: redirect("/moderate/editors-picks", status: 301)
  get "/critique-engagement/outreach", to: redirect("/moderate/outreach", status: 301)
  get "/critique-engagement/moderate", to: redirect("/moderate", status: 301)

  scope "/admin/plugins/critique-engagement", constraints: StaffConstraint.new do
    get "/report" => "admin/reports#index"
    get "/health" => "admin/reports#health"
    get "/outreach" => "admin/outreach#index"
    get "/outreach/:user_id/notes" => "admin/outreach#notes"
    post "/outreach/notes" => "admin/outreach#create"
    post "/outreach/claim" => "admin/outreach#claim"
    delete "/outreach/claim" => "admin/outreach#unclaim"
    post "/outreach/exclusion" => "admin/outreach#exclude"
    delete "/outreach/exclusion" => "admin/outreach#unexclude"
  end

  scope "/admin/plugins/critique-engagement", constraints: AdminConstraint.new do
    get "/close-account/:user_id" => "admin/account_closures#show"
    get "/close-account/:user_id/status" => "admin/account_closures#status"
    post "/close-account/:user_id" => "admin/account_closures#create"
    post "/close-account/:user_id/files" => "admin/account_closures#retry_files"
  end
end

# Core serves its own profile and plugin pages by exact address. Without these,
# refreshing or bookmarking one of our tabs is a "page not found".
Discourse::Application.routes.draw do
  %w[users u].each do |root_path|
    get "#{root_path}/:username/critique-impact" => "users#show",
        :constraints => {
          username: RouteFormat.username,
        }
  end

  scope "/admin/plugins/discourse-npn-critique-engagement", constraints: StaffConstraint.new do
    get "/report" => "admin/plugins#show", :plugin_id => "discourse-npn-critique-engagement"
    get "/health" => "admin/plugins#show", :plugin_id => "discourse-npn-critique-engagement"
  end

  scope "/admin/plugins/discourse-npn-critique-engagement", constraints: AdminConstraint.new do
    get "/close-account/:user_id" => "admin/plugins#show",
        :plugin_id => "discourse-npn-critique-engagement"
  end
end
