import {parentPort} from 'node:worker_threads';
import {handleEngineText} from './salary-engine.mjs';

parentPort.on('message', ({id, text}) => {
  try { parentPort.postMessage({id, text: handleEngineText(text)}); }
  catch (error) { parentPort.postMessage({id, error: String(error?.message ?? error)}); }
});
