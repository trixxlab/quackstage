// The stage of the home page: the living music, the sound board and the duck.
// The sounds come from the bricks of Quackstage, and nothing is loaded before a click.
(() => {
  const stage = document.getElementById("stage");
  const AudioTools = window.AudioContext || window.webkitAudioContext;
  if (!stage || !AudioTools) return;

  const LAYERS = ["chords", "melody", "bass", "drums", "extra"];
  const FADE = 1.2; // As in the brick: seconds for a layer to come in.
  const play = document.getElementById("play");
  const danger = document.getElementById("danger");
  const lamps = [...stage.querySelectorAll(".q-lamp")];
  let context, playing, asked = 0, score;

  document.getElementById("controls").hidden = false;
  document.getElementById("board").hidden = false;

  const open = () => {
    context ||= new AudioTools();
    context.resume();
    return context;
  };
  const files = new Map();
  const load = (name) => {
    if (!files.has(name)) {
      const file = fetch(`${stage.dataset.audio}${name}.mp3`)
        .then((answer) => (answer.ok ? answer.arrayBuffer() : Promise.reject(answer.status)))
        .then((bytes) => context.decodeAudioData(bytes));
      file.catch(() => files.delete(name));
      files.set(name, file);
    }
    return files.get(name);
  };

  // Each layer has a step of danger from which it is heard.
  const light = (seconds) => {
    const level = danger.value / 100;
    stage.style.setProperty("--danger", level);
    stage.classList.toggle("q-afraid", Boolean(playing) && level >= 0.8);
    lamps.forEach((lamp, index) => {
      const heard = Boolean(playing) && level >= playing.steps[index];
      lamp.classList.toggle("q-lit", heard);
      if (!playing) return;
      const gain = playing.gains[index].gain;
      const now = context.currentTime;
      gain.cancelScheduledValues(now);
      gain.setValueAtTime(gain.value, now);
      gain.linearRampToValueAtTime(heard ? 1 : 0, now + seconds);
    });
  };

  const stop = () => {
    asked += 1;
    if (!playing) return;
    const old = playing;
    playing = null;
    old.out.gain.setTargetAtTime(0, context.currentTime, 0.1);
    old.sources.forEach((source) => source.stop(context.currentTime + 0.6));
    stage.classList.remove("q-playing");
    light(0);
  };

  const start = async () => {
    stop();
    const turn = asked;
    const name = stage.querySelector("[name=music]:checked").value;
    open();
    play.textContent = play.dataset.wait;
    try {
      score ||= await (await fetch(`${stage.dataset.audio}audio.json`)).json();
      const buffers = await Promise.all(LAYERS.map((layer) => load(`${name}-${layer}`)));
      if (turn !== asked) return;
      const music = score.musics[name];
      const out = context.createGain();
      out.gain.value = 0.8;
      out.connect(context.destination);
      const gains = [];
      const sources = buffers.map((buffer) => {
        const source = context.createBufferSource();
        const gain = context.createGain();
        gain.gain.value = 0;
        source.buffer = buffer;
        source.loop = true;
        // The file holds a little of its other end on both sides, see make_audio.gd.
        source.loopStart = score.margin / 2;
        source.loopEnd = score.margin / 2 + music.seconds;
        source.connect(gain).connect(out);
        gains.push(gain);
        return source;
      });
      const at = context.currentTime + 0.08;
      sources.forEach((source) => source.start(at, score.margin));
      playing = { out, gains, sources, steps: music.steps };
      stage.style.setProperty("--beat", `${60 / music.tempo}s`);
      stage.classList.add("q-playing");
      play.textContent = play.dataset.stop;
      light(0.15);
    } catch {
      if (turn === asked) play.textContent = play.dataset.error;
    }
  };

  play.addEventListener("click", () => {
    if (playing) {
      stop();
      play.textContent = play.dataset.play;
    } else start();
  });
  danger.addEventListener("input", () => light(FADE));
  stage.querySelectorAll("[name=music]").forEach((choice) => choice.addEventListener("change", start));
  light(0);

  const sound = async (name) => {
    open();
    const buffer = await load(`sound-${name}`);
    const source = context.createBufferSource();
    source.buffer = buffer;
    source.connect(context.destination);
    source.start();
  };
  document.getElementById("board").addEventListener("click", (event) => {
    const button = event.target.closest("[data-sound]");
    if (button) sound(button.dataset.sound).catch(() => {});
  });

  const duck = document.getElementById("duck");
  duck.addEventListener("click", () => {
    sound("quack").catch(() => {});
    duck.classList.remove("q-surprised");
    void duck.offsetWidth; // Starts the movement again.
    duck.classList.add("q-surprised");
  });
})();
