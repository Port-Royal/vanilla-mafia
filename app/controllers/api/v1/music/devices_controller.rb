# This device's FCM token: PUT registers or replaces it, DELETE drops it (on sign-out). Pushes reach only devices of
# active API tokens, so revoking the token on the site stops them too.
class Api::V1::Music::DevicesController < Api::V1::Music::BaseController
  rescue_from(::Music::RegisterDeviceService::Invalid) do |error|
    render_error(:unprocessable_content, "device_invalid", error.message, { errors: error.errors })
  end

  def update
    device = ::Music::RegisterDeviceService.call(current_api_token, fcm_token: params[:fcm_token], app_version: params[:app_version])
    render json: { device: Api::V1::MusicSerializer.device(device) }
  end

  def destroy
    device = current_api_token.music_device
    device.drop_push! if device
    head :no_content
  end
end
