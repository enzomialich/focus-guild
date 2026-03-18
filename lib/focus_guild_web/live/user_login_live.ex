defmodule FocusGuildWeb.UserLoginLive do
  use FocusGuildWeb, :live_view

  def mount(_params, _session, socket) do
    email = Phoenix.Flash.get(socket.assigns.flash, :email)
    form = to_form(%{"email" => email}, as: "user")
    {:ok, assign(socket, form: form, page_title: "Sign In")}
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
          <h1 class="text-2xl font-bold text-white">Welcome back</h1>
          <p class="mt-2 text-sm text-zinc-400">
            Don't have an account?
            <.link navigate={~p"/register"} class="font-semibold text-indigo-400 hover:text-indigo-300">
              Sign up
            </.link>
          </p>
        </div>

        <.form for={@form} id="login_form" action={~p"/login"} phx-update="ignore" class="space-y-5">
          <div>
            <label for="user_email" class="block text-sm font-medium text-zinc-300 mb-1.5">Email</label>
            <input
              type="email"
              name="user[email]"
              id="user_email"
              value={@form[:email].value}
              required
              class="w-full rounded-lg border border-zinc-600 bg-zinc-700/50 px-4 py-2.5 text-white placeholder-zinc-500 focus:border-indigo-500 focus:ring-1 focus:ring-indigo-500 transition-colors"
              placeholder="you@example.com"
            />
          </div>

          <div>
            <label for="user_password" class="block text-sm font-medium text-zinc-300 mb-1.5">Password</label>
            <input
              type="password"
              name="user[password]"
              id="user_password"
              required
              class="w-full rounded-lg border border-zinc-600 bg-zinc-700/50 px-4 py-2.5 text-white placeholder-zinc-500 focus:border-indigo-500 focus:ring-1 focus:ring-indigo-500 transition-colors"
              placeholder="••••••••"
            />
          </div>

          <button
            type="submit"
            class="w-full rounded-lg bg-indigo-600 px-4 py-2.5 text-sm font-semibold text-white shadow-lg shadow-indigo-600/25 hover:bg-indigo-500 transition-colors"
          >
            Sign in
          </button>
        </.form>
      </div>
    </div>
    """
  end
end
