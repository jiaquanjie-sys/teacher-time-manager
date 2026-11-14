import {readFileSync} from 'node:fs';
import {validatePack} from '../src/data-transfers.mjs';
const pack=JSON.parse(readFileSync(process.argv[2],'utf8').replace(/^\uFEFF/,''));
const canonical=JSON.parse(validatePack(pack));
console.log(JSON.stringify({schemaVersion:canonical.schemaVersion,
  classes:canonical.tables.tutoring_classes?.length,
  sessions:canonical.tables.tutoring_sessions?.length,
  salaryRecords:canonical.tables.salary_records?.length,
  notifications:canonical.tables.notification_jobs?.length,
  cleanup:canonical.cleanup??{}}));
