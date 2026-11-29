import CustomNotification from "discourse/lib/notification-types/custom";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";

// The key AwardNotifier stamps on the notifications it creates. Kept in
// step with DiscourseNpnCritiqueEngagement::AwardNotifier::MESSAGE.
const AWARD_MESSAGE = "npn_critique_engagement.notifications.award";

// Makes an award notification read as an award: a rosette instead of the
// generic bell, and "Valuable critique award on <topic>" instead of the
// topic title alone.
//
// Award notifications are of the built-in `custom` type, which every plugin
// shares, so the renderer extends the stock one and only speaks up for its
// own message — everyone else's custom notifications render exactly as they
// did.
export default {
  name: "npn-award-notification",

  initialize(container) {
    const siteSettings = container.lookup("service:site-settings");
    if (!siteSettings.npn_critique_engagement_enabled) {
      return;
    }

    withPluginApi((api) => {
      api.replaceIcon(`notification.${AWARD_MESSAGE}`, "award");

      api.registerNotificationTypeRenderer("custom", () => {
        return class extends CustomNotification {
          get isAward() {
            return this.notification.data.message === AWARD_MESSAGE;
          }

          get classNames() {
            const classes = super.classNames;
            if (this.isAward) {
              classes.push("npn-award-notification");
            }
            return classes;
          }

          get description() {
            const data = this.notification.data;
            if (!this.isAward || !data.award_label) {
              return super.description;
            }
            return i18n(
              "npn_critique_engagement.notifications.award_description",
              { award: data.award_label, topic: data.topic_title }
            );
          }
        };
      });
    });
  },
};
