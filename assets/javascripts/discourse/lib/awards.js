import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import I18n, { i18n } from "discourse-i18n";

// Awards are ordinary discourse-reactions reactions that this plugin treats
// as honors: they carry more weight in the scorer, they decide the hall of
// fame, and they earn post-tied badges. Two settings describe them and they
// are not interchangeable:
//
//   npn_critique_award_reactions — every emoji that *counts* as an award,
//     including the legacy names used before the custom rosettes existed.
//     Use this to read award state off a post.
//   npn_critique_award_menu — the awards the button *offers*, in display
//     order, with their labels. Never includes the legacy names.

function settingList(value) {
  return (value || "").split("|").filter(Boolean);
}

// Every emoji that counts as an award, for reading state off a post.
export function awardReactionIds(siteSettings) {
  return settingList(siteSettings.npn_critique_award_reactions);
}

// The awards the button offers: [{ id, label, description, ownerOnly }, ...]
// in setting order. Anything the reactions plugin would reject is dropped
// here rather than offered and failed on click. Owner-only awards are
// flagged rather than filtered, because whether to show them depends on who
// is looking — see `isTopicOwner`.
export function awardMenu(siteSettings) {
  const anyEmojiAllowed = siteSettings.discourse_reactions_allow_any_emoji;
  const enabled = new Set(
    settingList(siteSettings.discourse_reactions_enabled_reactions)
  );
  const ownerOnly = new Set(
    settingList(siteSettings.npn_critique_owner_only_awards)
  );

  return settingList(siteSettings.npn_critique_award_menu)
    .map((entry) => {
      // Only the first colon separates emoji from label, so a label may
      // contain one.
      const separator = entry.indexOf(":");
      const id = (separator === -1 ? entry : entry.slice(0, separator)).trim();
      const label =
        separator === -1 ? "" : entry.slice(separator + 1).trim() || id;

      return {
        id,
        label: label || id,
        description: awardDescription(id),
        ownerOnly: ownerOnly.has(id),
      };
    })
    .filter((award) => award.id && (anyEmojiAllowed || enabled.has(award.id)));
}

// Whether the viewer is the photographer whose work is being critiqued.
// TopicViewSerializer carries the topic author as `user_id`; `created_by`
// covers the paths where only the topic details are loaded.
export function isTopicOwner(post, currentUser) {
  if (!currentUser || !post?.topic) {
    return false;
  }
  const ownerId = post.topic.user_id ?? post.topic.details?.created_by?.id;
  return !!ownerId && ownerId === currentUser.id;
}

// The one-line explanation shown under an award's name. Translations exist
// for the awards this plugin ships; an award an admin adds simply shows its
// label alone rather than a missing-translation string.
function awardDescription(id) {
  const key = `npn_critique_engagement.awards.descriptions.${id}`;
  return I18n.lookup(key) === undefined ? null : i18n(key);
}

// How many awards a post has received, across every counting emoji.
export function awardCount(post, awardIds) {
  const ids = new Set(awardIds);
  return (post?.reactions || []).reduce(
    (total, reaction) =>
      ids.has(reaction.id) ? total + reaction.count : total,
    0
  );
}

// How many times one specific award was given on a post.
export function reactionCount(post, reactionId) {
  return (
    (post?.reactions || []).find((reaction) => reaction.id === reactionId)
      ?.count || 0
  );
}

// The award the viewer has already given on this post, if any. Reactions
// allow one per member per post, so there is at most one.
export function currentAwardId(post, awardIds) {
  const given = post?.current_user_reaction?.id;
  return given && awardIds.includes(given) ? given : null;
}

// Whether a topic sits in the critique category or one of its
// subcategories — the only place awards are offered.
export function inCritiqueCategory(topic, siteSettings, site) {
  const categoryId = parseInt(siteSettings.npn_critique_category, 10);
  if (!categoryId || !topic) {
    return false;
  }
  if (topic.category_id === categoryId) {
    return true;
  }
  const category = site.categories.find((c) => c.id === topic.category_id);
  return category?.parent_category_id === categoryId;
}

// Whether the viewer can give, swap or take back an award on this post
// right now.
export function canChangeAward(post) {
  if (!post || post.topic?.archived) {
    return false;
  }
  // Past the undo window a reaction is locked, so it can be neither
  // removed nor swapped for an award.
  const current = post.current_user_reaction;
  if (current && !current.can_undo) {
    return false;
  }
  return !!post.likeAction?.canToggle;
}

// Reactions allow one reaction per member per post, so an award takes the
// place of whatever that member already left. True when giving one would
// cost the viewer an ordinary reaction (a like, say) they already gave.
export function awardReplacesReaction(post, awardIds) {
  const current = post?.current_user_reaction;
  return !!current && !awardIds.includes(current.id);
}

// How long a press waits for the forum. A slow answer isn't lost by this: the
// forum is asked what became of the award.
const PATIENCE_MS = 20000;

// The last press on each post that the forum hasn't confirmed: { awardId, give }.
const unconfirmed = new WeakMap();

// ajax() that fails when no answer comes. On its own it never settles when the
// connection drops, and it waits for as long as a silent one stays open. In
// Firefox a closed connection can also look like a success with an empty text.
function answerTo(url, options) {
  const request = ajax(url, { ...options, ignoreUnsent: false });

  return new Promise((resolve, reject) => {
    const giveUp = () => reject({ jqXHR: { readyState: 0 } });
    const timer = setTimeout(() => {
      request.abort();
      giveUp();
    }, PATIENCE_MS);
    request
      .then(
        (answer) => (typeof answer === "object" ? resolve(answer) : giveUp()),
        reject
      )
      .finally(() => clearTimeout(timer));
  });
}

// The connection dropped or fell silent, or a server in front of the forum gave
// up on it, as with "504 Gateway Timeout".
function isUnanswered({ jqXHR }) {
  return (
    jqXHR?.readyState === 0 ||
    (jqXHR?.status >= 502 && jqXHR.status !== 503 && !jqXHR.responseJSON)
  );
}

function showReactions(post, state) {
  post.reactions = state.reactions ?? [];
  post.current_user_reaction = state.current_user_reaction ?? null;
  post.current_user_used_main_reaction =
    !!state.current_user_used_main_reaction;
  post.reaction_users_count = state.reaction_users_count ?? 0;
}

// Gives the award, or takes it back if the viewer already gave that one.
//
// Both endpoints return the post freshly serialized. Copying the four
// reaction fields back is what keeps the reactions button, the reaction
// list under the post, the award button and the composer prompt in sync
// without a reload — discourse-reactions marks all four as tracked post
// properties.
//
// The request is a toggle, so sending it twice undoes it. When no answer comes,
// the award may be there all the same: the forum is asked what it has, and
// asked again before the next press sends anything. If the unconfirmed press
// gave an award, that one gives it too, even if it has turned up on the post
// since.
export async function toggleAward(post, awardId, appEvents) {
  const earlier = unconfirmed.get(post);
  const give =
    (earlier?.awardId === awardId && earlier.give) ||
    post.current_user_reaction?.id !== awardId;
  const isDone = (state) =>
    (state.current_user_reaction?.id === awardId) === give;
  const look = () => answerTo(`/posts/${post.id}.json`);
  const toggle = () =>
    answerTo(
      `/discourse-reactions/posts/${post.id}/custom-reactions/${awardId}/toggle.json`,
      { type: "PUT" }
    );

  unconfirmed.set(post, { awardId, give });

  let result;
  try {
    result = earlier && (await look());
    if (!result || !isDone(result)) {
      result = await toggle();
      if (!isDone(result)) {
        // This press undid what it was meant to do. An earlier press or another
        // tab got there first, or the browser sent the request twice: browsers do
        // that by themselves when a connection closes before the answer.
        showReactions(post, result);
        result = await toggle();
      }
    }
  } catch (error) {
    if (!isUnanswered(error)) {
      throw error;
    }
    const state = await look().catch(() => null);
    // Out of reach now, but the page may have heard of the award meanwhile.
    result = state ?? post;
    showReactions(post, result);
    if (!isDone(result)) {
      const outcome = give ? "saved" : "taken_back";
      throw noAnswer(state ? `not_${outcome}` : `maybe_not_${outcome}`);
    }
  }

  unconfirmed.delete(post);
  showReactions(post, result);

  appEvents.trigger("discourse-reactions:reaction-toggled", {
    post: result,
    reaction: result.current_user_reaction,
  });

  return result;
}

function noAnswer(key) {
  const message = i18n(`npn_critique_engagement.awards.no_answer.${key}`);
  return { jqXHR: { responseJSON: { message } } };
}

// Why an award couldn't be changed, for as long as that is news. After a lost
// answer the award can still turn up on the post, and "try again" would then
// stand beside an award that is there.
export class AwardFailure {
  constructor(error, post) {
    this.text = extractError(error);
    this.post = post;
    this.reactionId = post.current_user_reaction?.id;
  }

  get message() {
    return this.post.current_user_reaction?.id === this.reactionId
      ? this.text
      : null;
  }
}

// How much a reply actually says, in characters, once quoted text is taken
// out — quoting a wall of someone else's words is not a critique. The
// client-side cousin of the scorer's quote-stripped length, measured off
// the cooked HTML because that is what the browser has.
export function critiqueLength(cooked) {
  if (!cooked) {
    return 0;
  }
  const doc = new DOMParser().parseFromString(cooked, "text/html");
  doc
    .querySelectorAll("aside.quote, blockquote, .onebox, pre")
    .forEach((element) => element.remove());
  return doc.body.textContent.replace(/\s+/g, " ").trim().length;
}

// Whether the "Helpful critique?" row appears under this post for this
// viewer. One definition, shared by the row itself and by the post-menu
// button, which steps aside wherever the row is already asking — two ways
// to give the same award an inch apart is one too many.
//
// The row is deliberately picky, because a question under every reply
// would be wallpaper by the third post:
//   - critiques only — regular replies in the critique category, by someone
//     other than the photographer, and not the viewer's own;
//   - substantive ones only — at least npn_critique_award_row_min_length
//     characters once quotes are stripped;
//   - only while the viewer can give or change an award, or has given one.
export function showsAwardRow(post, { siteSettings, site, currentUser }) {
  if (
    !post ||
    !currentUser ||
    !siteSettings.npn_critique_engagement_enabled ||
    !siteSettings.npn_critique_award_row_enabled ||
    !siteSettings.discourse_reactions_enabled
  ) {
    return false;
  }

  // The first post is the photo, small actions and whispers are not
  // critiques, and nobody awards their own reply.
  if (post.post_number <= 1 || post.post_type !== 1 || post.yours) {
    return false;
  }

  if (!inCritiqueCategory(post.topic, siteSettings, site)) {
    return false;
  }

  // The photographer answering in their own thread is not critiquing it,
  // and the scorer never counts an award there.
  const ownerId = post.topic.user_id ?? post.topic.details?.created_by?.id;
  if (ownerId && post.user_id === ownerId) {
    return false;
  }

  const given = currentAwardId(post, awardReactionIds(siteSettings));
  if (!canChangeAward(post) && !given) {
    return false;
  }

  const isOwner = isTopicOwner(post, currentUser);
  return (
    critiqueLength(post.cooked) >=
      siteSettings.npn_critique_award_row_min_length &&
    awardMenu(siteSettings).some((award) => !award.ownerOnly || isOwner)
  );
}
