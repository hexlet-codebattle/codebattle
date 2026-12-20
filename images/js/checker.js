const { readFileSync, readdirSync } = require('fs');
const { createContext, runInContext } = require('vm');
const { Writable } = require('stream');
const { Console } = require('console');
const { performance } = require('perf_hooks');
const { API, ModuleKind, ScriptTarget } = require('typescript/sync');
const _ = require('lodash');
const R = require('rambda');

const limitLength = 100;
const limitCode = ' ...';
const execution_result = [];

function transpile(source) {
  const compiler = new API();
  try {
    return compiler.transpileModule(source, {
      compilerOptions: { target: ScriptTarget.ESNext, module: ModuleKind.CommonJS },
    }).outputText;
  } finally {
    compiler.close();
  }
}

const run = function run(args = []) {
  let output = '';
  const fakeStream = new Writable();
  const myConsole = new Console(fakeStream);

  fakeStream.write = function(chank) {
    if (typeof chank == 'string') output += chank;

    if (output.length > limitLength + limitCode.length)
      output = output.slice(0, limitLength - 1) + limitCode;
  };

  const toOut = ({ type = '', value = '', time = 0 }) => {
    execution_result.push(
      {
        type,
        time,
        value,
        output,
      })
    output = '';
  };

  process.chdir('./check');
  const list = readdirSync('./', 'utf-8');

  list.sort((a, b) => a.length - b.length);

  const file = list.find((e) => e.indexOf('solution') != -1);

  if (!file) throw new Error('No find solution file!');

  const scriptTest = readFileSync(file, 'utf-8');
  process.chdir('../');
  const context = createContext({
    require(name = '') {
      switch (name) {
        case 'lodash':
          return _;
        case 'rambda':
          return R;
      }
      throw new Error('No find module!');
    },
    console: myConsole,
    module: {
      exports: {},
    },
    get exports() {
      return this.module.exports;
    },
  });

  try {
    runInContext(transpile(scriptTest), context);

    if (output) toOut({ type: 'output', value: output });

    for (const a of args) {
      const now = performance.now();
      let runner = context.exports;

      if (typeof runner != 'function') runner = runner.default;
      try {
        toOut({
          type: 'result',
          value: runner(...a),
          time: (performance.now() - now).toFixed(5),
        });
      } catch (e) {
        toOut({
          type: 'error',
          value: e.toString(),
          time: (performance.now() - now).toFixed(5),
        });
      }
    }
  } catch (e) {
    throw e;
  }
};
const asserts = readFileSync('./check/asserts.json', 'utf-8');
args = JSON.parse(asserts).arguments
run(args)
console.log(JSON.stringify(execution_result));
