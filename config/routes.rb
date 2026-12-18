AtomicAdmin::Engine.routes.draw do
  namespace :api do
    namespace :admin do
      # NOTE: these are the "legacy" routes that the old admin app relies on. They don't follow the same conventions as the new API.
      # They are also not namespaces under /api/admin/v0 but rather /api/admin/*
      scope module: "v0" do
        resources :atomic_lti_platform
        resources :atomic_lti_install
        resources :atomic_tenant_deployment
        post '/atomic_tenant_deployment/search', to: 'atomic_tenant_deployment#search'

        resources :atomic_tenant_platform_guid_strategy
        post '/atomic_tenant_platform_guid_strategy/search', to: 'atomic_tenant_platform_guid_strategy#search'

        resources :atomic_tenant_client_id_strategy
        post '/atomic_tenant_client_id_strategy/search', to: 'atomic_tenant_client_id_strategy#search'
      end

      namespace :v1 do
        get :about, to: "about#show"

        resources :jobs, only: [:index, :show, :destroy] do
          collection do
            get :stats
            post :retry_all
            post :delete_all
          end
          member do
            post :retry, action: :retry_job
          end
        end

        resources :lti_platforms
        resources :lti_installs
        resources :tenant_deployments
        resources :sites

        resources :applications do
          member do
            get :interactions
          end

          resources :application_instances do
            member do
              get :interactions
              post :restore
            end

            resources :tenant_client_id_strategies
            resources :tenant_platform_guid_strategies
            resources :tenant_deployments
            resources :stats
            resources :users do
              collection do
                post :bulk_update
              end
            end

            # Backs the `capabilities` interaction; the host supplies its
            # provider. See AtomicAdmin::V1::RoleCapabilitiesController.
            if AtomicAdmin.application_instance_interactions.for_type(:capabilities).any?
              resource :role_capabilities, only: [:show, :update] do
                get :scopes
              end
            end

            AtomicAdmin.application_instance_interactions.for_type(:resource).each do |interaction|
              controller_name = interaction.key.to_s.pluralize
              resources controller_name do
                collection do
                  get :interactions
                end
              end
            end
          end
        end
      end
    end
  end
end
