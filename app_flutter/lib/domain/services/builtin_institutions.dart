const defaultInstitutionId = 'inst-default';
const builtinInstitutionNames = <String, String>{
  'inst-default': '文小星',
  'inst-ruixue': '睿学',
};
bool isBuiltinInstitution(String? id) =>
    builtinInstitutionNames.containsKey(id);
