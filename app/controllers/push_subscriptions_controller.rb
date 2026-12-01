class PushSubscriptionsController < ApplicationController
  def vapid_public_key
    render json: { public_key: Setting.vapid_keys[:public_key] }
  end

  def create
    subscription = Current.user.push_subscriptions.find_or_initialize_by(endpoint: subscription_params[:endpoint])
    subscription.assign_attributes(
      family: Current.family,
      p256dh: subscription_params[:p256dh],
      auth: subscription_params[:auth],
      user_agent: request.user_agent
    )

    if subscription.save
      render json: { status: "subscribed", id: subscription.id }, status: :created
    else
      render json: { errors: subscription.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def destroy
    Current.user.push_subscriptions.where(endpoint: params[:endpoint]).destroy_all
    head :no_content
  end

  private

    def subscription_params
      params.require(:push_subscription).permit(:endpoint, :p256dh, :auth)
    end
end
