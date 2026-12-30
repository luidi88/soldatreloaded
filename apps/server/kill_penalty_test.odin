package server

import sa "core:container/small_array"
import "core:testing"

import "../../core/game"
import net "../../core/network"

// The respawn a death asked for in a game of `mode` waits: by the player's own /kill
// (`own`), or as an admin's pkill. Two soldiers placed, past the spawn protection.
@(private = "file")
asked_death_respawn :: proc(t: ^testing.T, mode: game.Game_Mode, own: bool) -> (respawn: i32) {
	gather_test_enter_assets()
	sv := new(Server)
	defer free(sv)
	settings := game.DEFAULT_GAME_SETTINGS
	settings.mode = mode
	sv.game = new(game.Game)
	defer {
		game.game_destroy(sv.game)
		free(sv.game)
	}
	testing.expect(t, game.game_init(sv.game, settings, authority = true))
	testing.expect(t, game.game_start_round(sv.game, "ctf_Guardian", seed = 7))
	sv.streams = new([MAX_PLAYERS]net.Server_Stream)
	defer free(sv.streams)
	sv.players[0].joined = true
	game.soldier_place(sv.game, 0, .Alpha, remote = false)
	game.soldier_place(sv.game, 1, .Bravo, remote = false)
	commands: [MAX_PLAYERS]game.Command
	for _ in 0 ..< 300 do game.game_tick(sv.game, &commands)

	if own {
		player_command(sv, 0, "kill")
	} else {
		sv.suicides[0] = Death_Asked{} // as admin.odin's pkill asks it
	}
	ask_deaths(sv)
	game.game_tick(sv.game, &commands)
	for ruling in sa.slice(&sv.game.output.rulings) {
		if kill, is_kill := ruling.(game.Kill); is_kill && kill.target == 0 do return kill.respawn
	}
	testing.expect(t, false, "the asked death is ruled")
	return
}

// A player's own /kill waits kill_penalty besides its respawn; an admin's pkill of the
// same soldier at the same moment does not; nor does a run's, whose retry is a /kill.
@(test)
own_kill_waits_the_penalty :: proc(t: ^testing.T) {
	own := asked_death_respawn(t, .CTF, own = true)
	admin := asked_death_respawn(t, .CTF, own = false)
	testing.expect_value(t, own - admin, game.DEFAULT_GAME_SETTINGS.kill_penalty)
	testing.expect(t, game.DEFAULT_GAME_SETTINGS.kill_penalty > 0, "the penalty is on by default")

	run_own := asked_death_respawn(t, .Run, own = true)
	run_admin := asked_death_respawn(t, .Run, own = false)
	testing.expect_value(t, run_own, run_admin)
}
