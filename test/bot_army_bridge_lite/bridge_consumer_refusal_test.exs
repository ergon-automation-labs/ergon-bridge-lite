defmodule BotArmyBridgeLite.BridgeConsumerRefusalTest do
  @moduledoc """
  Six doors on this bot answered a missing field in their own words under
  `:validation_error` — `"title required"`, `"query required"`, `"task_id required"` (three
  times), `"name required"`, `"schema_version 1.0 and project_id required"`.

  The sentence named a field but not the door: a caller reading `"task_id required"` cannot
  tell which of three doors refused it, or which fields the others want. Now the fields live
  in `@requires`, keyed by subject, and one function turns the table into the answer — so the
  refusal and the advertised contract cannot drift.

  A body that is not JSON is answered as a *JSON* problem: it used to be told "title
  required", which blames a field the caller may well have sent.
  """
  use ExUnit.Case, async: true

  alias BotArmyBridgeLite.BridgeConsumer

  defp refusal(subject, params) do
    subject
    |> BridgeConsumer.refuse_or_invalid(params, "fallback sentence", :validation_error)
    |> Jason.decode!()
  end

  describe "a door that lacks a field names it" do
    test "each converted door names its own contract" do
      cases = [
        {"bridge.task.create", ["title"]},
        {"bridge.task.get", ["task_id"]},
        {"bridge.task.search", ["query"]},
        {"bridge.task.update", ["task_id"]},
        {"bridge.task.complete", ["task_id"]},
        {"bridge.project.create", ["name"]},
        {"bridge.project.update", ["schema_version", "project_id"]}
      ]

      for {subject, required} <- cases do
        body = refusal(subject, %{})

        assert body["ok"] == false
        assert body["code"] == "missing_fields", subject
        assert body["missing"] == required, subject

        assert body["error"] ==
                 "#{subject} needs #{Enum.join(required, ", ")}; " <>
                   "missing: #{Enum.join(required, ", ")}"
      end
    end

    test "a blank or whitespace value is missing, not a value" do
      for value <- [nil, "", "   ", "\n\t"] do
        body = refusal("bridge.task.get", %{"task_id" => value})

        assert body["code"] == "missing_fields", "task_id #{inspect(value)} was accepted"
        assert body["missing"] == ["task_id"]
      end
    end

    test "a door with no requirements keeps its own sentence" do
      body = refusal("bridge.task.list", %{})

      assert body["code"] == "validation_error"
      assert body["error"] == "fallback sentence"
      refute Map.has_key?(body, "missing")
    end
  end

  describe "the body a refusal describes" do
    test "a body that will not decode is an empty map, naming no fields" do
      assert BridgeConsumer.payload_or_empty("{not json") == %{}
      assert BridgeConsumer.payload_or_empty(nil) == %{}
      assert BridgeConsumer.payload_or_empty("[1,2]") == %{}
    end

    test "a decodable body is read back, because `with`'s else cannot see it" do
      assert BridgeConsumer.payload_or_empty(~s({"task_id": "t-1"})) == %{"task_id" => "t-1"}
    end
  end

  describe "the refusal says who asked" do
    test "an undeclared sender is null, never a guess" do
      assert refusal("bridge.task.get", %{})["origin"] == %{"bot" => nil, "node" => nil}
    end

    test "a sender the consumer already recorded is named" do
      BotArmyLibraryRuntime.Correlation.remember([
        {"x-source-bot", "surface_discord"},
        {"x-source-node", "air"}
      ])

      on_exit(fn -> BotArmyLibraryRuntime.Correlation.remember([]) end)

      assert refusal("bridge.task.get", %{})["origin"] == %{
               "bot" => "surface_discord",
               "node" => "air"
             }
    end
  end

  describe "the advertised contract" do
    test "every door publishes exactly the fields it refuses without" do
      for %{subject: subject, required: required} <- BridgeConsumer.subjects() do
        assert required == BridgeConsumer.required_fields(subject)
      end

      assert BridgeConsumer.required_fields("bridge.task.create") == ["title"]
      assert BridgeConsumer.required_fields("bridge.world.snapshot") == []
    end

    test "the bot answers exactly the doors the bridge advertised" do
      # Spelled out rather than derived: a door quietly dropped from the table would
      # otherwise take its own assertion with it.
      assert Enum.map(BridgeConsumer.subjects(), & &1.subject) == [
               "bridge.task.create",
               "bridge.task.list",
               "bridge.task.get",
               "bridge.task.search",
               "bridge.task.update",
               "bridge.task.complete",
               "bridge.project.create",
               "bridge.project.list",
               "bridge.project.update",
               "bridge.world.snapshot",
               "bridge.logs.search"
             ]
    end
  end
end
