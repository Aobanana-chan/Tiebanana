import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_contract/tieba_contract.dart';
import 'package:tieba_contract/testing.dart';
import 'package:tiebanana/app/global.dart';
import 'package:tiebanana/features/account/data/account_store.dart';

class _RejectedLoginApi extends DemoTiebaApi {
  int calls = 0;

  @override
  bool get isLogin => true;

  @override
  Future<MyUserData> getMyInfo() async {
    calls++;
    throw NetAPIError(
      type: NetAPIErrorType.actionFalied,
      redoTimes: 0,
      errorMessage: '1990006 请手动完成登录',
    );
  }
}

class _SlowLoginApi extends DemoTiebaApi {
  _SlowLoginApi(this._completer);

  final Completer<MyUserData> _completer;
  int calls = 0;

  @override
  bool get isLogin => true;

  @override
  Future<MyUserData> getMyInfo() {
    calls++;
    return _completer.future;
  }
}

MyUserData _user(int uid, String name) => MyUserData(
      id: uid,
      uid: uid,
      name: name,
      nameShow: name,
      isLogin: true,
      isVerify: false,
      portrait: 'p$uid',
      portraitUrl: 'https://example.com/$uid.png',
      likeForumNum: 1,
      postNum: 2,
      concernNum: 3,
      fansNum: 4,
      intro: '',
      userSex: 1,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('启动账号刷新被拒绝时不重试、不清除本地账号，也不阻止后续初始化', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{'uid': '123'});
    Global.profile = await SharedPreferences.getInstance();
    final api = _RejectedLoginApi();
    Global.tiebaAPI = api;

    await Global.refreshLoggedInUser();

    expect(api.calls, 1);
    expect(Global.profile.getString('uid'), '123');
    expect(api.isLogin, isTrue);
  });

  test('已有本地 uid 时启动不等待弱网账号刷新，后台完成后不重建首页页签', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    Global.profile = await SharedPreferences.getInstance();
    Global.documentsPath = null;
    await AccountStore.rememberLogin(_user(123, '旧昵称'));

    final completer = Completer<MyUserData>();
    final api = _SlowLoginApi(completer);
    Global.tiebaAPI = api;
    final int revisionBefore = AccountStore.changes.value;

    // 即使网络一直挂起，也必须立刻返回。
    await Global.refreshLoggedInUserOnStartup(
      missingUidTimeout: const Duration(milliseconds: 30),
    );
    expect(api.calls, 1);
    expect(AccountStore.currentUid, '123');

    // 后台刷新完成后更新本地元数据，但不触发整组页签重建。
    completer.complete(_user(123, '新昵称'));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(AccountStore.current?.name, '新昵称');
    expect(AccountStore.changes.value, revisionBefore);
  });

  test('缺少本地 uid 且弱网超时时放行启动，后续回包仍补齐账号信息', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    Global.profile = await SharedPreferences.getInstance();
    Global.documentsPath = null;

    final completer = Completer<MyUserData>();
    final api = _SlowLoginApi(completer);
    Global.tiebaAPI = api;
    final int revisionBefore = AccountStore.changes.value;

    await Global.refreshLoggedInUserOnStartup(
      missingUidTimeout: const Duration(milliseconds: 20),
    );
    expect(api.calls, 1);
    expect(AccountStore.currentUid, isNull);

    completer.complete(_user(456, '补齐账号'));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(AccountStore.currentUid, '456');
    expect(AccountStore.current?.name, '补齐账号');
    expect(AccountStore.changes.value, revisionBefore + 1);
  });

  test('后台刷新期间账号已切换或退出时，丢弃旧请求结果以免串号', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    Global.profile = await SharedPreferences.getInstance();
    Global.documentsPath = null;
    await AccountStore.rememberLogin(_user(123, '账号A'));

    final completer = Completer<MyUserData>();
    final oldApi = _SlowLoginApi(completer);
    Global.tiebaAPI = oldApi;

    final Future<void> pending = Global.refreshLoggedInUser();
    // 模拟用户已切换到另一个账号（后端实例已重建）。
    await AccountStore.rememberLogin(_user(999, '账号B'));
    Global.tiebaAPI = DemoTiebaApi(latency: Duration.zero);

    completer.complete(_user(123, '过期账号A'));
    await pending;

    expect(AccountStore.currentUid, '999');
    expect(AccountStore.current?.name, '账号B');
  });
}
