import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import '../../../domain/services/record_sync_store.dart';

class SyncConflictGuide extends StatefulWidget {
  const SyncConflictGuide({super.key,required this.store,required this.canWrite});
  final RecordSyncStore store;
  final bool Function() canWrite;
  @override
  State<SyncConflictGuide> createState()=>_SyncConflictGuideState();
}
class _SyncConflictGuideState extends State<SyncConflictGuide> {
  bool? keepLocal;
  int completed=0;
  String? error;
  DateTime? dateOf(Map? row) {
    for(final field in ['actual_start','scheduled_at','start_at','start_date','occurrence_date','date_key']) {
      final value=row?[field];
      if(value is String) {
        final date=DateTime.tryParse(value);
        if(date!=null) return date.toLocal();
      }
    }
    return null;
  }
  String title(String table,Map? row) {
    if(row==null) return '已删除';
    if(row['name']!=null||row['title']!=null) return '${row['name']??row['title']}';
    final classId=row['class_id'];
    if(classId!=null) {
      final found=widget.store.db.select('SELECT name FROM tutoring_classes WHERE id=?',[classId]);
      if(found.isNotEmpty) return '${found.first['name']}';
    }
    return switch(table) {'user_preferences'=>'个人设置','salary_records'=>'薪资记录','schedule_entries'=>'学校课程','tutoring_sessions'=>'辅导课程',_=>'资料记录'};
  }
  static const labels={'name':'名称','title':'标题','scheduled_at':'排课时间','actual_start':'开始时间','actual_end':'结束时间',
    'start_time':'开始时间','end_time':'结束时间','day_of_week':'星期','teaching_week':'教学周','duration_minutes':'分钟数','status':'状态',
    'amount':'金额','notes':'备注','subject':'学科','location':'地点','lesson_type':'课程类型','trial_kind':'试听类型','is_settled':'是否结算'};
  Widget candidate(String table,Map? row,Map? other,bool local) {
    final changed={...?row?.keys,...?other?.keys}.where((k)=>row?[k]!=other?[k]&&!['id','updated_at','created_at'].contains(k)).take(12);
    return InkWell(onTap:()=>setState(()=>keepLocal=local),child:Card(
      color:keepLocal==local?Theme.of(context).colorScheme.primaryContainer:null,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12),side:BorderSide(color:keepLocal==local?Theme.of(context).colorScheme.primary:Colors.grey.shade300,width:2)),
      child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(local?'本机版本':'云端版本',style:const TextStyle(fontWeight:FontWeight.bold)),
        Text(title(table,row)),
        if(row==null) const Text('保留此版本将删除该记录'),
        if(dateOf(row)!=null) Text('${dateOf(row)}'.replaceFirst(':00.000','')),
        for(final k in changed) Text('${labels[k]??k}：${row?[k]??'无'}',maxLines:3,overflow:TextOverflow.ellipsis),
        if(keepLocal==local) const Padding(padding:EdgeInsets.only(top:8),child:Text('✓ 已选中')),
      ]))));
  }
  Widget week(String table,Map? local,Map? remote) {
    final left=dateOf(local),right=dateOf(remote);
    if(left==null&&right==null) return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Expanded(child:candidate(table,local,remote,true)),Expanded(child:candidate(table,remote,local,false))]);
    final anchors=[if(left!=null) left,if(right!=null && (left==null || right.subtract(Duration(days:right.weekday-1)).difference(left.subtract(Duration(days:left.weekday-1))).inDays.abs()>=7)) right];
    return Column(children:[for(final anchor in anchors) Builder(builder:(context) {
      final monday=DateTime(anchor.year,anchor.month,anchor.day).subtract(Duration(days:anchor.weekday-1));
      bool matches(DateTime? a,DateTime b)=>a!=null&&a.year==b.year&&a.month==b.month&&a.day==b.day;
      return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${monday.year}-${monday.month}-${monday.day} 起的一周'),
        SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          for(var day=0;day<7;day++) SizedBox(width:160,child:Column(children:[
            Padding(padding:const EdgeInsets.all(8),child:Text('周${['一','二','三','四','五','六','日'][day]} ${monday.add(Duration(days:day)).month}/${monday.add(Duration(days:day)).day}')),
            if(matches(left,monday.add(Duration(days:day)))) candidate(table,local,remote,true),
            if(matches(right,monday.add(Duration(days:day)))) candidate(table,remote,local,false),
          ])),
        ])),
      ]);
    }),if(left==null) candidate(table,local,remote,true),if(right==null) candidate(table,remote,local,false)]);
  }
  @override
  Widget build(BuildContext context) {
    final conflicts=widget.store.conflicts;
    if(conflicts.isEmpty) return AlertDialog(title:const Text('选择已保存'),content:const Text('联网后将校验并提交选择结果。如云端再次变化，会重新提示核对。'),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('返回工作台'))]);
    final conflict=conflicts.first, table=conflict['table_name'] as String,key=conflict['record_key'] as String;
    final local=widget.store.localRow(table,key),remote=conflict['payload']==null?null:jsonDecode(conflict['payload'] as String) as Map;
    return Dialog(child:SizedBox(width:1180,child:ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height-64),child:Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('处理冲突 · 已选择 $completed 条 · 剩余 ${conflicts.length} 条',style:Theme.of(context).textTheme.titleLarge),
      const Padding(padding:EdgeInsets.symmetric(vertical:12),child:Text('点击要保留的任务卡，再确认当前选择。可稍后处理，进度会保留。')),
      const Padding(padding:EdgeInsets.only(bottom:8),child:Text('保留本机记课：采用本机整行（含已完成状态与实际时间），提交时由服务端按当前版本整组确认。')),
      const Padding(padding:EdgeInsets.only(bottom:12),child:Text('采用云端改期：采用云端整行，本机这次记课撤回，请按新时间重新记课。')),
      Flexible(child:SingleChildScrollView(child:week(table,local,remote))),
      if(error!=null) Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      Row(mainAxisAlignment:MainAxisAlignment.end,children:[
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('稍后处理')),
        FilledButton(onPressed:keepLocal==null?null:() {
          try {
            if(!widget.canWrite()) throw StateError('请先联网验证账号权限，选择尚未提交');
            final db=widget.store.db;
            final queryOnly=db.select('PRAGMA query_only').first.values.first;
            db.execute('PRAGMA query_only=OFF');
            try {
              widget.store.choose(table,key,keepLocal:keepLocal!);
            } finally {
              db.execute('PRAGMA query_only=$queryOnly');
            }
            setState((){completed++;keepLocal=null;error=null;});
          } catch(e) {setState(()=>error=userErrorMessage(e));}
        },child:const Text('确认此选择')),
      ]),
    ])))));
  }
}
