# discourse-npn-critique-engagement

Critique engagement scoring, recognition, and moderation tools for Nature
Photographers Network. One score, three surfaces: smarter moderation, private
motivation, public recognition.

## What it does

- **Rolling nightly scoring** — a scheduled job scores every member active in
  the critique category (and its subcategories) over the trailing window
  (`npn_critique_window_days`, default 90): critiques weighted by substance
  (length tiers after quote-stripping, capped like bonus, discounted
  follow-ups) balanced against photos posted. One row per member; nothing
  resets — contributions age out of the window naturally. On the 1st, a
  monthly snapshot records each member's standing for badges, trends, and
  history.
- **Recognition chips** — currently-Excellent members ("Critique Guide") and
  permanent-badge holders ("Critique Steward") get a labeled chip next to
  their name on every post and on the user card. Positive signals only;
  `npn_critique_chip_min_tier` can extend chips to Healthy members.
- **Give-and-take count** (`npn_critique_given_chip_enabled`, off by default)
  — a small public count next to poster names and on the user card: how many
  threads the member critiqued in the rolling window. It only appears at or
  above `npn_critique_given_chip_min_count`, so it can celebrate generosity
  but never mark anyone as a taker — a count with no denominator has no bad
  values, only good ones and absence. It reads as a band ("Gave 10+
  critiques…"), never an exact figure, so it can't be divided into a member's
  publicly countable topic count to recover the ratio it replaced.
- **Rising Critic** (`npn_critique_rising_enabled`) — each month, the most
  generous new-member critic earns a one-time badge, a distinctly styled
  spotlight chip for the following month, a mention in the highlights topic,
  a congratulations PM, and a permanent place on the hall of fame. Quiet
  months award nobody.
- **Award reactions** — reactions listed in `npn_critique_award_reactions`
  (from discourse-reactions) add a capped bonus to the critique they land on,
  with extra weight when the award comes from the topic owner. Awards
  received show on the private impact panel and the admin report. Degrades
  gracefully when discourse-reactions is not installed.
- **Award button** (`npn_critique_award_button_enabled`) — awards otherwise
  hide inside the reactions picker, behind a hover on a heart. This puts them
  on their own post-menu button, to the left of the like button on critique
  replies, showing the post's award count. It opens a modal that names and
  explains each award (`npn_critique_award_menu` sets which are offered and in
  what order; `npn_critique_engagement.awards.descriptions` in
  `client.en.yml` carries the explanations, keyed by emoji name). Awards are
  still reactions, and reactions allow one per member per post, so giving an
  award replaces that member's existing reaction — the modal says so before
  they click. Hidden on the viewer's own posts, on archived topics, and for
  anonymous visitors, since none of them can give an award. It also
  steps aside on any reply that shows the award row (below), so in practice
  it appears on short replies and on the photographer's own.
  - The awards are hidden from the reactions picker, so there is one path to
    giving one and nobody hands out an honor without reading what it means.
    Awards already given still show as rosettes in the reaction list under
    the post, which is where the community sees who was honored. The hiding
    rule is CSS keyed on the `award-` emoji name prefix, the same convention
    the rosette sizing uses — an award emoji named otherwise stays in the
    picker.
  - `npn_critique_owner_only_awards` (default `award-helped-my-work`) hides
    an award from everyone except the topic's author. Only the photographer
    can say a critique changed how they work, so offering that award to a
    passer-by would turn a first-hand report into a second opinion. The
    modal tells the photographer why the award is theirs alone.
- **Award prompt** (`npn_critique_award_prompt_enabled`) — photographers
  thank a critic by replying, not by pressing a button, so the post-menu
  button is rarely used by the one person whose award means the most. When
  the topic's author replies to a critique of their own photo, a strip above
  the editor asks whether that critique helped and offers the awards in one
  tap — no modal, and the composer stays open. It shows the award they have
  already given, warns before an award replaces a like, and can be dismissed.
  Nobody else sees it. It only appears when replying to one particular post,
  not on a topic-level reply. While it shows, the reply box opens taller by
  about the strip's height, so the typing area keeps its room, and it goes
  back when the strip is dismissed. On a phone it sits below the editor
  instead: there the editor slides up over the composer's fields as soon as
  it takes focus, which would hide the strip exactly while the thanks is
  being written.
- **Award row** (`npn_critique_award_row_enabled`) — the button waits to be
  noticed; this asks. A quiet "Helpful critique? Give it an award:" row sits
  directly under a critique, with the awards one tap away, for every
  signed-in reader except the critique's author. Only substantive critiques
  get one (`npn_critique_award_row_min_length` characters once quotes are
  stripped, 300 by default), never the photographer's own replies in their
  thread, so the question does not turn into wallpaper. The photographer
  sees it too, with the award only they can give.
  Where the row shows, the post-menu button steps aside, so a critique never
  offers the same award twice an inch apart.
- **Rework prompt** (`npn_critique_rework_prompt_enabled`) — a reworked
  image is the proof a critique landed, and the one moment the photographer
  knows exactly who to thank. When they open their own topic after reworking
  it (a revision shared through discourse-npn-revised-critique, or an image
  posted in the thread after someone replied), a banner above the posts asks
  whose critique helped and lists every critic; one tap gives that critic
  the photographer-only award. Several critics can be thanked. It stops
  asking once an award is given or the photographer says "Not now".
- **Award notifications** (`npn_critique_award_notifications_enabled`) — an
  award is a reaction underneath, so it used to arrive as "X reacted to your
  post", indistinguishable from a like. The critic now gets a notification
  with a rosette that names the award ("Valuable critique award on …"), and
  the generic reaction notification is skipped for awards so they are told
  once. Swapping an award rewords the notification; taking it back removes
  it.
- **A short award menu** — `npn_critique_award_menu` offers Valuable
  critique, Valuable processing tip and (photographer only) Helped my work.
  Thoughtful response is no longer offered, because choosing between it and
  Valuable critique was the hesitation between a reader and a thank-you;
  the ones already given still count, show and earn their badge.
- **One reaction per member per post** — awards are still reactions, so
  giving one replaces a like the member already left (every surface warns
  first). Lifting that means storing awards apart from reactions, with a
  migration for the ones already given; it has been left alone until the
  Reach numbers say it is holding awards back.
- **Awards in the Reach table** — the admin report's weekly Reach series
  carries awards given and the number of distinct members who gave them, so
  it is visible within a couple of weeks whether a change to how awards are
  asked for actually moved anything.
- **Staff surface** — tier + score on the user card (staff only), an admin
  report with trend arrows and tier filtering, a category health dashboard,
  and the moderator tools under `/moderate` (see below).
- **Private member surface** — "Your critique impact" on the member's own
  profile: current tier, weighted critique count, ratio, one concrete next
  action, badge progress, and month-by-month history. Never visible to anyone
  else.
- **Public surface** — monthly leaderboard (`/critique-engagement/leaderboard`),
  hall of fame (`/critique-engagement/hall-of-fame`), three recognition badges
  with flair groups, a pinned season-close winners topic, and a dismissible
  give-and-take composer reminder. No public surface ever shows a low tier,
  a raw score, or a weighted critique count — the leaderboard and highlights
  topic show ranked names only, and the numbers behind the ranking stay on
  the admin report and each member's own private impact panel.

## Moderator tools (`/moderate`)

All staff-only. The dashboard at `/moderate` gathers everything a moderator
triages: images still waiting for a substantive critique (new members first),
posts in the New Members category that need more replies, threads reworked
after critique, this week's pick board, and the top of the outreach and
welcome queues.

- **The pick board shows every genre, every week** — the full genre
  vocabulary, not just the genres posted to lately, so a quiet genre reads
  as an empty slot instead of vanishing. Each row also carries the genre's
  entry count since its last pick and when that pick was made, linking
  straight into the queue's since-last-pick view — the group a moderator
  judging on an accumulate cadence actually considers.
- **Accumulate genres** (`npn_critique_accumulate_genres`, default `astro`)
  run on that cadence officially: no weekly "no pick yet" nag, just the pool
  since the last pick, flagged "Pool ready to judge" once it reaches
  `npn_critique_accumulate_min_entries`. The cadence is a default, not a
  gate — an outstanding entry can still be picked the week it appears.
- **Reworked after critique** — threads whose photographer posted an updated
  image after someone critiqued the original. The loop closing is the most
  on-mission thing the community produces and is invisible to every list
  keyed on topic creation date, so it gets its own panel, newest rework
  first, linking to the rework post itself. Already-picked threads drop off.

### Editors' picks (`/moderate/editors-picks`)

The weekly pick queue: one Sunday-anchored week of images with each poster's
engagement standing beside them.

- **Weeks turn over at Pacific midnight on Sunday** (1am Mountain), not at
  UTC midnight, so a Saturday-evening image belongs to the week that is
  closing rather than the one about to open. The boundary is resolved through
  `America/Los_Angeles` in `PickWeek`, so it holds across daylight saving.
  The queue, the dashboard board, and no-pick declarations all read the same
  clock.
- **Defaults to the last finished week** — moderators pick after a week
  closes, so with no explicit week the queue opens on the week that just
  ended, not the empty one that just started.
- **Poster context on every card** — the poster's give-and-take standing
  (tier, score, photos shared, threads critiqued) sits beside each image,
  along with how many of their images became Editors' Picks in the last 12
  months, a signal moderators use when judging.
- **Week and genre live in the URL** (`?week=YYYY-MM-DD&tag=birds`), so the
  browser back button, bookmarks, and links shared between moderators land on
  the same view. The genre dropdown always offers the full genre vocabulary,
  even genres with no posts that week.
- **A since-last-pick window** (`?tag=astro&window=since_last_pick`) shows a
  genre's whole pool since its slot was last filled instead of one week:
  everything posted since the pick was made, plus older threads whose author
  posted a reworked image since (marked on the card, linking to the rework).
  This is the view for accumulate-cadence genres, where "this week" is
  usually empty and the judgable group is everything since the last pick. A
  genre never picked falls back to the scoring window. The dashboard's
  per-genre entry counts link here and count the same pool.
- **Picking** declares which genre the pick fills (tags overlap; the
  declaration doesn't) and can include a public reason that becomes the pick
  note's body. With `npn_critique_pick_finalize_minutes` set, picks are
  staged with an undo window before anything member-visible happens; on
  finalize the topic is tagged, a small-action note is posted, the badge is
  granted, and a congratulations PM goes out. Picks can also be made from a
  post's admin menu.
- **A hand-added tag is recoverable** — a pick counts as real only once its
  moderator note exists (matching how the dashboard board counts picks), so a
  topic that only carries the pick tag someone added by hand shows as
  "tagged, not picked" with the Pick button kept. One click finalizes it —
  the already-present tag is a harmless no-op, and the note, badge, genre,
  and PM all follow. (The member feed still treats the tag as the source of
  truth, so a hand-tagged image surfaces to members immediately either way.)
- **"No pick this week"** — on the dashboard board a moderator can declare a
  deliberate no-pick for a genre when nothing strong enough was posted. It
  shows as a judged empty slot, distinct from a slot nobody got to, resets
  with the pick week like picks, and is superseded by an actual pick.

### Editors' Picks gallery (`/editors-picks`)

The latest weekly pick in each category, with links to all of that category's
picks, then every year's winners as a 3x3 grid of square crops, first places
first. Each year has its own address (`/editors-picks/2025`).

- **Categories** on the front page come from `npn_fair_feed_pick_genres`.
- **Links** to the selection criteria and the older archive come from
  `npn_editors_picks_criteria_url` and `npn_editors_picks_archive_url`.
- **The old Editors' Picks topic** sends people here once its number is in
  `npn_editors_picks_replaced_topic_id`. Setting it to 0 opens the topic again.
- **2018 to 2025** ship with the plugin in
  `config/editors_picks_archive.json`, collected from the old announcements.
- **2026 onwards** comes from the places set on the year-end overview. Only
  admins can open a year until they publish it from that page. Changing a
  place on a published year updates its page.
- **The banner** announces a year on every page once it is published, for
  `npn_editors_picks_banner_days` days (14, or 0 for no banner). It goes away
  for anyone who closes it or opens the year's page.
- Each winner links to the original critique when the viewer can open it.
  Visitors don't see photographs by members who keep their topics for
  members only.
- The year's announcement topic, set on the overview, gets a link to its page
  above the first post.

### Year-end picks (`/moderate/year-end`)

Each year the moderators rank their favorite weekly Editors' Picks, and an
admin sets First, Second, and Third in each category. The steps and the rules
for choosing are written out in the "How year-end picks work" box at the top
of the overview, so that box is the place to start each December.

- **The year** runs Dec 15 to Dec 14 (`npn_year_end_window_start`). Only
  members in `npn_year_end_eligible_groups` (the active members) can win.
- **Categories** come from `npn_year_end_categories` as
  `key:Label:tags:Group`. A category's list is every pick carrying its tags,
  so fix tags on the year's picks before the lists open. `;` separates
  alternative tag sets, and `-tag` leaves a tag out.
- **Moderators** rank a top 5 (`npn_year_end_top_count`) in each category
  their group covers, and click "Mark my list done". The overview shows who
  is done.
- **Picks by other categories' moderators** are kept off a list only when
  they also fit the picker's own category (`npn_year_end_filter_by_picker`).
  `npn_year_end_former_moderators` maps moderators who have stepped down to
  the category they picked for.
- **The overview** (`/moderate/year-end/overview`, admins) combines the
  votes, and is where places are set. One award per member is enforced,
  except in the categories in `npn_year_end_one_award_exempt` (Black and
  White).
- **Public gallery page panel** holds the intro, the Nature Photographer of
  the Year (username and paragraph; up to six of their picks from the year
  are shown with it, most-voted first), and the congratulations topic.
  "Draft a winners topic" is optional, since the year's page already lists
  every winner.
- **Publish** opens the year's page to everyone, starts the banner, and sends
  each winner one message from the admin who published, listing their places
  and linking to the page. A year is only messaged once.

### Outreach (`/moderate/outreach`)

Two queues with opposite valences: priority-outreach members (posting far
more than they give) and promising new members to welcome (already giving).
Each row shows the member's genres, standing, and a shared contact log.

- **Claims** — "I'll reach out" marks a member as taken so two moderators
  don't write the same person. The claimer gets one reminder PM
  (`npn_critique_claim_reminder_hours`) and stale claims expire
  (`npn_critique_claim_expiry_days`).
- **Sending the member a PM completes the claim automatically** — the
  contact is logged with the PM's title and the claim clears. Welcoming in a
  thread instead still needs the contact logged by hand (a thread reply is
  too ambiguous to auto-detect).
- **Copy template** — each row offers starting-point DM texts (welcome,
  invite to critique, softer hello, follow-up) with usernames pre-filled and
  bracketed spots for the personal parts. The texts are locale strings
  (`npn_critique_engagement.admin.outreach.templates`), editable under
  Admin > Customize > Text.
- **"Leave them be"** — some members have been contacted for years and are
  not going to change, and without this they sit at the top of the queue
  forever while every moderator rediscovers them. Setting a member aside
  takes them off both outreach queues and the dashboard's mini lists, and
  releases any outstanding claim.

  The exclusion is deliberately narrow: the member is still scored, still
  ranked in the feed, still badged, still counted in the community's numbers,
  and still sees the composer nudge. Only their presence on a moderator's
  to-do list changes.

  A reason is required, because the moderator who wonders two years from now
  where this member went will read it. Exclusions are indefinite by default
  or can run out after a set period ("give them six months"), and they show
  in a **Set aside (N)** section below the queues with one-click undo, so the
  decision stays visible and reversible rather than becoming a hole nobody
  can audit. The member's full contact log is untouched.

## Closing a member's account

An administrator opens a member's page in the admin area and presses **Close
account**. It is for members who asked for it: their photographs, posts and the
personal conversations they started go for good, and what other members wrote
in public threads stays.

- **The page shows everything first** and changes nothing: what goes, what
  stays, and every post by somebody else that quotes the member or shows one
  of their photographs, each with a box to tick. Nothing is ticked at first.
  One press ticks the quotes and photographs that are certain to be the
  member's alone, and earlier versions that quote them. It leaves out pictures
  that somebody else uploaded, and places that may have somebody else's words
  or picture in them (`Ownership`). An administrator ticks those one by one.
  The page also lists the member's own posts that other people wrote in, like
  wikis, because those go whole. The button works once the member's username
  has been typed.
- **Videos are deleted by hand**, because they are on Vimeo. The page lists the
  ones that the member uploaded with the button of `discourse-npn-vimeo-upload`.
  Links that nothing is noted for, like pasted ones, are in a list of their own,
  to look at first. Videos that somebody else uploaded, and links that the member
  only quotes, aren't listed.
- **Threads are emptied, not deleted**, because deleting a first post deletes
  the critiques under it. They lose their title, text, photograph, earlier
  versions and the submission form's fields, and belong to the system account.
- **A conversation goes whole only when it's certain** that the member wrote it
  as a conversation. One that was a public thread once, or that staff made of
  moved posts or gave to the member, is treated like a thread. What came with a
  merged account counts as the member's own, except for a conversation that staff
  had given to that account before the merge.
- **All or nothing.** A background job does it in one database transaction. It
  deletes nothing until no thread belongs to the member any more, and at the
  end it compares other members' posts with how they were. If anything
  doesn't match, everything is undone and the page says why.
- **Files come last**, because they can't be undone. A file that another
  member's post still shows is kept. If the forum restarts in between, a
  scheduled job goes on with them. Discourse keeps deleted files in its bin for
  `purge_deleted_uploads_grace_period_days`.
- **Nobody is notified**, and no thread moves in the lists.
- **Administrators only.** Staff accounts, the forum's own accounts and the
  administrator's own account are refused.
- **The staff log keeps** that an account was closed, when and by whom.
- **It doesn't need `can_permanently_delete`**, which can stay off.
- **Pick a quiet hour for 1,000 posts or more.** It takes up to about 8
  minutes for 3,300 posts on a big forum. Until it is done, nobody can post in
  the member's threads, and uploads anywhere on the forum can wait or fail.

The steps are in `lib/discourse_npn_critique_engagement/account_closing/`.
`Inventory` decides what happens to each post and thread, and `Closer` has the
order of the steps.

## Setup

1. Enable `npn critique engagement enabled` and set `npn critique category`.
2. Wait for (or trigger) the `Jobs::NpnCritiqueScoresRefresh` nightly job.
3. Optional: enable badges (`npn critique badges enabled`), create/select the
   two flair groups, enable the nudge banner and the season-close topic.

Every formula parameter, tier boundary, and badge threshold is a site setting
(prefix `npn_critique_`).

## Formula provenance

The scoring formula is ported directly from the tuned Data Explorer prototype
(July 2026): the aggregation lives in
`DiscourseNpnCritiqueEngagement::Scorer::AGGREGATES_SQL`, the scoring branches
in `DiscourseNpnCritiqueEngagement::Formula.score` (Ruby, so the private
panel can simulate "N more critiques reaches Healthy" with the exact curve).
The critique category is scoped together with its subcategories.

One deliberate difference: the prototype scored a rolling 3-month window,
while the plugin scores calendar months (spec §9). Tier boundaries were
calibrated on the 3-month run and should be re-validated against a monthly
window before launch — they are all site settings.
