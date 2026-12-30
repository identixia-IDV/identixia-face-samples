import React, {useCallback, useEffect, useRef} from 'react';
import {BackHandler, StatusBar, StyleSheet, View} from 'react-native';
import {WebView, WebViewMessageEvent} from 'react-native-webview';
import {call} from '@identixia/react-native-face-sdk';

import workspace from './src/workspace';

const CANVAS = '#f3f6fc';

/** The Identixia workspace in a full-screen web view. It draws the home screen, feature pages, and tab bar, and runs on the SDK. */
export default function App() {
  const web = useRef<WebView>(null);
  const canGoBack = useRef(false);

  const inject = useCallback((script: string) => web.current?.injectJavaScript(`${script}; true;`), []);

  const onMessage = useCallback(
    (event: WebViewMessageEvent) => {
      const message = JSON.parse(event.nativeEvent.data);
      if (message.type !== 'bridge') return;
      call(message.method, message.args).then(
        value => inject(`window.ixReply(${message.id}, true, ${JSON.stringify(value ?? null)})`),
        error => inject(`window.ixReply(${message.id}, false, ${JSON.stringify(String(error?.message ?? error))})`),
      );
    },
    [inject],
  );

  useEffect(() => {
    const subscription = BackHandler.addEventListener('hardwareBackPress', () => {
      if (!canGoBack.current) return false;
      web.current?.goBack();
      return true;
    });
    return () => subscription.remove();
  }, []);

  return (
    <View style={styles.screen}>
      <StatusBar barStyle="dark-content" backgroundColor={CANVAS} />
      <WebView
        ref={web}
        style={styles.web}
        originWhitelist={['*']}
        source={{html: workspace, baseUrl: 'https://localhost/'}}
        onMessage={onMessage}
        onNavigationStateChange={state => (canGoBack.current = state.canGoBack)}
        contentInsetAdjustmentBehavior="never"
        automaticallyAdjustContentInsets={false}
        bounces={false}
        javaScriptEnabled
        domStorageEnabled
        allowFileAccess
        allowsInlineMediaPlayback
        allowsBackForwardNavigationGestures
        mediaPlaybackRequiresUserAction={false}
        mediaCapturePermissionGrantType="grant"
        webviewDebuggingEnabled={__DEV__}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  screen: {flex: 1, backgroundColor: CANVAS},
  web: {flex: 1, backgroundColor: CANVAS},
});
