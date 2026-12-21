# Be sure to restart your server when you modify this file.

# Define an application-wide content security policy.
# See the Securing Rails Applications Guide for more information:
# https://guides.rubyonrails.org/security.html#content-security-policy-header

Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src  :self
    policy.base_uri     :self
    policy.form_action  :self
    policy.frame_src    :self
    policy.connect_src  :self
    policy.manifest_src :self
    policy.worker_src   :self, :blob
    policy.font_src     :self, :data, :blob
    policy.img_src      :self, :https, :data, :blob
    policy.media_src    :self, :data, :blob
    policy.object_src   :none
    policy.script_src   :self, :wasm_unsafe_eval
    # Keep unsafe-inline on style-src (without nonces) so Mermaid SVGs, OverType,
    # and dynamic highlight/popover positioning continue working.
    policy.style_src    :self, :unsafe_inline
  end

  # Generate a fresh per-request cryptographic nonce for importmap and inline scripts.
  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src]
  config.content_security_policy_nonce_auto = true
end
