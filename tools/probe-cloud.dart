import '../app_flutter/lib/data/remote/cloud_client.dart';
void main() async {
 final c=CloudClient('https://api.teacherdesk.top');
 print(await c.request('GET','/health'));
 try{await c.request('POST','/v1/login',{'email':'tls-probe@example.invalid','password':'not-a-real-account-password'});}catch(e){print(e);if(e is CloudFailure)print('HTTP ${e.status}');}
}
