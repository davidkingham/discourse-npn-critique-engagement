# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module Admin
    # Closing a member's account at their own request. Administrators only, and not
    # moderators, because it deletes things for good.
    class AccountClosuresController < ::Admin::AdminController
      requires_plugin DiscourseNpnCritiqueEngagement::PLUGIN_NAME

      # GET /admin/plugins/critique-engagement/close-account/:user_id
      # Changes nothing. With the preview, unless a run is going on or done.
      def show
        closure = AccountClosure.find_by(user_id: params[:user_id])
        user = User.find_by(id: params[:user_id])
        raise Discourse::NotFound if user.nil? && closure.nil?

        refusal = user && AccountClosing.refusal(user, current_user)
        json = { closure: closure && closure_json(closure), refusal: refusal }
        json[:user] = { id: user.id, username: user.username, name: user.name } if user
        if user && refusal.nil? && !closure&.busy?
          json[:preview] = AccountClosing::Preview.new(user).as_json
        end
        render json: json
      end

      # GET /admin/plugins/critique-engagement/close-account/:user_id/status
      def status
        closure = AccountClosure.find_by(user_id: params[:user_id])
        raise Discourse::NotFound if closure.nil?

        render json: { closure: closure_json(closure) }
      end

      # POST /admin/plugins/critique-engagement/close-account/:user_id
      def create
        user = User.find_by(id: params[:user_id])
        raise Discourse::NotFound if user.nil?
        AccountClosing.check!(user, current_user)
        if !AccountClosing.same_name?(user, params.require(:username))
          raise AccountClosing::Stop.new(:wrong_name)
        end

        closure =
          AccountClosure.start!(
            user: user,
            acting_user: current_user,
            digest: params.require(:digest).to_s,
            # One string, because Rails takes only so many parameters.
            chosen: params[:chosen].to_s.split(",").uniq,
          )
        ::Jobs.enqueue(:npn_close_account, closure_id: closure.id, attempt: closure.attempt)
        render json: { closure: closure_json(closure) }, status: :accepted
      rescue AccountClosing::Stop => e
        render_json_error(
          I18n.t("npn_critique_engagement.account_closing.errors.#{e.reason}"),
          status: 422,
        )
      end

      # POST /admin/plugins/critique-engagement/close-account/:user_id/files
      def retry_files
        closure = AccountClosure.find_by(user_id: params[:user_id], state: "files")
        raise Discourse::NotFound if closure.nil?

        closure.update!(result: closure.result.merge("files_failed" => 0))
        ::Jobs.enqueue(:npn_finish_account_closure, closure_id: closure.id)
        render json: { closure: closure_json(closure) }, status: :accepted
      end

      private

      def closure_json(closure)
        {
          state: closure.shown_state,
          reason: closure.shown_reason,
          progress: AccountClosing::Progress.new(closure.id).read,
          result: closure.result,
          closed_at: closure.closed_at,
          closed_by: closure.acting_user&.username,
        }
      end
    end
  end
end
