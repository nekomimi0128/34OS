'use strict';
/* Stub of the puyoai4 extension for client diagnosis: same id and block
 * definition as the real extension, but plan() returns a constant
 * immediately without doing any work. */
class PuyoAIV4Stub {
  getInfo() {
    return {
      id: 'puyoai4',
      name: 'Puyo AI v4',
      color1: '#2a9d8f',
      blocks: [
        {
          opcode: 'plan',
          blockType: Scratch.BlockType.REPORTER,
          text: 'AI plan board [BOARD] queue [QUEUE] fever [FEVER] gauge [GAUGE] remain [REMAIN] req [REQ] seed [SEED] keep [KEEP] mywarn [MYWARN] oppwarn [OPPWARN] layer1 [LAYER1] layer2 [LAYER2] bonusN [BONUSN] bonusF [BONUSF] rates [RATES] elapsed [ELAPSED] oppgauge [OPPGAUGE] oppfever [OPPFEVER]',
          arguments: {
            BOARD: { type: Scratch.ArgumentType.STRING, defaultValue: '' },
            QUEUE: { type: Scratch.ArgumentType.STRING, defaultValue: '' },
            FEVER: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            GAUGE: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            REMAIN: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            REQ: { type: Scratch.ArgumentType.NUMBER, defaultValue: 1 },
            SEED: { type: Scratch.ArgumentType.NUMBER, defaultValue: 5 },
            KEEP: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            MYWARN: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            OPPWARN: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            LAYER1: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            LAYER2: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            BONUSN: { type: Scratch.ArgumentType.STRING, defaultValue: '' },
            BONUSF: { type: Scratch.ArgumentType.STRING, defaultValue: '' },
            RATES: { type: Scratch.ArgumentType.STRING, defaultValue: '' },
            ELAPSED: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            OPPGAUGE: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
            OPPFEVER: { type: Scratch.ArgumentType.NUMBER, defaultValue: 0 },
          },
        },
      ],
    };
  }

  plan(args) {
    return '3,0';
  }
}

if (typeof Scratch !== 'undefined' && Scratch.extensions && Scratch.extensions.register) {
  Scratch.extensions.register(new PuyoAIV4Stub());
}
