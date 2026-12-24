import botica_core/report
import botica_server/bulletin_board as board
import gleam/erlang/process

const news = report.Waiting(hospital: "h", medicine: "m", needed: 1)

fn start() {
  let name = process.new_name("board_test")
  let assert Ok(_) = board.start(name)
  name
}

pub fn everyone_hears_test() {
  let name = start()
  let me = process.new_subject()
  let done = process.new_subject()
  process.spawn(fn() {
    let other = process.new_subject()
    assert board.join(name, other)
    process.send(done, "listo")
    let assert Ok(heard) = process.receive(other, 1000)
    assert heard == news
    process.send(done, "oyó")
  })
  assert board.join(name, me)
  assert process.receive(done, 1000) == Ok("listo")
  board.publish(name, news)
  assert process.receive(me, 1000) == Ok(news)
  assert process.receive(done, 1000) == Ok("oyó")
}

pub fn closed_connections_are_forgotten_test() {
  let name = start()
  let ready = process.new_subject()
  process.spawn(fn() {
    assert board.join(name, process.new_subject())
    process.send(ready, Nil)
  })
  assert process.receive(ready, 1000) == Ok(Nil)
  process.sleep(50)
  assert board.count(name) == 0
}
