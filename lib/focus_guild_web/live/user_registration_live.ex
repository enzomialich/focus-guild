defmodule FocusGuildWeb.UserRegistrationLive do
  use FocusGuildWeb, :live_view
  require Logger

  alias FocusGuild.Accounts
  alias FocusGuild.Accounts.User

  def mount(_params, _session, socket) do
    changeset = Accounts.change_user_registration(%User{})

    {:ok,
     socket
     |> assign(:page_title, "Sign Up")
     |> assign(:form, to_form(changeset))}
  end

  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset =
      %User{}
      |> Accounts.change_user_registration(user_params)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, form: to_form(changeset))}
  end

  def handle_event("save", %{"user" => user_params}, socket) do
    Logger.info("Registration form submitted",
      module: __MODULE__,
      email: user_params["email"],
      username: user_params["username"]
    )

    case Accounts.register_user(user_params) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> put_flash(:info, "Account created! Please sign in.")
         |> redirect(to: ~p"/login")}

      {:error, %Ecto.Changeset{} = changeset} ->
        Logger.warning("Registration form validation failed",
          module: __MODULE__,
          errors: inspect(changeset.errors)
        )

        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  def render(assigns) do
    ~H"""
    <div class="mx-auto max-w-md mt-16">
      <div class="rounded-2xl border border-zinc-700/50 bg-zinc-800/50 p-8">
        <div class="text-center mb-8">
          <div class="mx-auto flex h-14 w-14 items-center justify-center rounded-xl bg-indigo-600 shadow-lg shadow-indigo-600/20 mb-4">
            <svg xmlns="http://www.w3.org/2000/svg" class="h-7 w-7 text-white" viewBox="0 0 20 20" fill="currentColor">
              <path fill-rule="evenodd" d="M11.3 1.046A1 1 0 0112 2v5h4a1 1 0 01.82 1.573l-7 10A1 1 0 018 18v-5H4a1 1 0 01-.82-1.573l7-10a1 1 0 011.12-.38z" clip-rule="evenodd" />
            </svg>
          </div>
          <h1 class="text-2xl font-bold text-white">Join the Guild</h1>
          <p class="mt-2 text-sm text-zinc-400">
            Already have an account?
            <.link navigate={~p"/login"} class="font-semibold text-indigo-400 hover:text-indigo-300">
              Sign in
            </.link>
          </p>
        </div>

        <.form
          for={@form}
          id="registration_form"
          phx-submit="save"
          phx-change="validate"
          class="space-y-5"
        >
          <div>
            <label for="user_username" class="block text-sm font-medium text-zinc-300 mb-1.5">Username</label>
            <input
              type="text"
              name={@form[:username].name}
              id="user_username"
              value={Phoenix.HTML.Form.normalize_value("text", @form[:username].value)}
              phx-debounce="blur"
              required
              class={[
                "w-full rounded-lg border bg-zinc-700/50 px-4 py-2.5 text-white placeholder-zinc-500 focus:ring-1 transition-colors",
                @form[:username].errors == [] && "border-zinc-600 focus:border-indigo-500 focus:ring-indigo-500",
                @form[:username].errors != [] && "border-red-500 focus:border-red-500 focus:ring-red-500"
              ]}
              placeholder="your_username"
            />
            <.field_errors errors={@form[:username].errors} />
          </div>

          <div>
            <label for="user_email" class="block text-sm font-medium text-zinc-300 mb-1.5">Email</label>
            <input
              type="email"
              name={@form[:email].name}
              id="user_email"
              value={Phoenix.HTML.Form.normalize_value("text", @form[:email].value)}
              phx-debounce="blur"
              required
              class={[
                "w-full rounded-lg border bg-zinc-700/50 px-4 py-2.5 text-white placeholder-zinc-500 focus:ring-1 transition-colors",
                @form[:email].errors == [] && "border-zinc-600 focus:border-indigo-500 focus:ring-indigo-500",
                @form[:email].errors != [] && "border-red-500 focus:border-red-500 focus:ring-red-500"
              ]}
              placeholder="you@example.com"
            />
            <.field_errors errors={@form[:email].errors} />
          </div>

          <div>
            <label for="user_password" class="block text-sm font-medium text-zinc-300 mb-1.5">Password</label>
            <input
              type="password"
              name={@form[:password].name}
              id="user_password"
              value={Phoenix.HTML.Form.normalize_value("text", @form[:password].value)}
              phx-debounce="blur"
              required
              class={[
                "w-full rounded-lg border bg-zinc-700/50 px-4 py-2.5 text-white placeholder-zinc-500 focus:ring-1 transition-colors",
                @form[:password].errors == [] && "border-zinc-600 focus:border-indigo-500 focus:ring-indigo-500",
                @form[:password].errors != [] && "border-red-500 focus:border-red-500 focus:ring-red-500"
              ]}
              placeholder="••••••••"
            />
            <.field_errors errors={@form[:password].errors} />
          </div>

          <button
            type="submit"
            phx-disable-with="Creating account..."
            class="w-full rounded-lg bg-indigo-600 px-4 py-2.5 text-sm font-semibold text-white shadow-lg shadow-indigo-600/25 hover:bg-indigo-500 transition-colors"
          >
            Create account
          </button>
        </.form>
      </div>
    </div>
    """
  end

  defp field_errors(assigns) do
    assigns = assign(assigns, :translated, Enum.map(assigns.errors, &translate_error/1))

    ~H"""
    <p :for={msg <- @translated} class="mt-1 text-xs text-red-400"><%= msg %></p>
    """
  end

  defp translate_error({msg, opts}) do
    Enum.reduce(opts, msg, fn {key, value}, acc ->
      String.replace(acc, "%{#{key}}", fn _ -> to_string(value) end)
    end)
  end
end
